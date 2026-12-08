#!/system/bin/sh
# Loaded by the roaming daemon. All times follow the phone's local timezone.
SCHEDULE_STATE=/data/adb/wifi_smart_roam.schedule.state
SCHEDULE_BLOCKED=0
SCHEDULE_WINDOW_KEY=

# Pure selector: $1=YYYYMMDD, $2=weekday Mon=1..Sun=7, $3=HHMM,
# $4=previous day YYYYMMDD (only used for overnight windows).
schedule_resolve_window() {
  SCHEDULE_WINDOW_KEY=
  [ "${SCHEDULE_ENABLED:-0}" = 1 ] || return
  case "$SCHEDULE_MODE" in ONCE|WEEKLY) ;; *) return ;; esac
  case "$SCHEDULE_START:$SCHEDULE_END" in
    [0-2][0-9][0-5][0-9]:[0-2][0-9][0-5][0-9]) ;;
    *) return ;;
  esac
  [ "$SCHEDULE_START" != "$SCHEDULE_END" ] || return

  start_day=$1
  start_weekday=$2
  now_hhmm=$3

  # Comparing fixed-width HHMM values as integers uses decimal semantics.
  if [ "$SCHEDULE_START" -lt "$SCHEDULE_END" ]; then
    [ "$now_hhmm" -ge "$SCHEDULE_START" ] &&
      [ "$now_hhmm" -lt "$SCHEDULE_END" ] || return
  else
    if [ "$now_hhmm" -ge "$SCHEDULE_START" ]; then
      : # Started today and runs past midnight.
    elif [ "$now_hhmm" -lt "$SCHEDULE_END" ]; then
      start_day=$4
      start_weekday=$(( (start_weekday + 5) % 7 + 1 ))
    else
      return
    fi
  fi

  if [ "$SCHEDULE_MODE" = ONCE ]; then
    [ "$start_day" = "$SCHEDULE_DATE" ] || return
  else
    case "$SCHEDULE_DAYS" in [01][01][01][01][01][01][01]) ;; *) return ;; esac
    selected_day=$(printf '%s' "$SCHEDULE_DAYS" | cut -c "$start_weekday")
    [ "$selected_day" = 1 ] || return
  fi
  SCHEDULE_WINDOW_KEY="$start_day.$SCHEDULE_START.$SCHEDULE_END.$SCHEDULE_MODE"
}

schedule_wifi_enabled() {
  cmd wifi status 2>/dev/null | grep -q '^Wifi is enabled'
}

schedule_save_marker() {
  umask 077
  printf '%s|%s\n' "$1" "$2" > "$SCHEDULE_STATE"
}

# Tracks ownership: only re-enable Wi-Fi if WE switched it off.
# If Wi-Fi was already OFF, or user manually turns it ON, respect that.
schedule_tick() {
  SCHEDULE_BLOCKED=0
  [ -f "$CONF" ] || return
  . "$CONF"
  [ "${SCHEDULE_ENABLED:-0}" = 1 ] || [ -f "$SCHEDULE_STATE" ] || return

  now_epoch=$(date +%s)
  set -- $(date '+%Y%m%d %u %H%M')
  [ "$#" -eq 3 ] || return
  previous=$(date -d "@$((now_epoch - 86400))" +%Y%m%d 2>/dev/null)
  [ -n "$previous" ] || return
  schedule_resolve_window "$1" "$2" "$3" "$previous"

  marker=
  [ -f "$SCHEDULE_STATE" ] && IFS= read -r marker < "$SCHEDULE_STATE"
  marker_type=${marker%%|*}
  marker_window=${marker#*|}
  [ "$marker" != "$marker_window" ] || marker_type=

  if [ -n "$SCHEDULE_WINDOW_KEY" ]; then
    if [ "$marker_window" = "$SCHEDULE_WINDOW_KEY" ]; then
      case "$marker_type" in
        OVERRIDE) return ;;
        MANUAL)
          if schedule_wifi_enabled; then
            schedule_save_marker OVERRIDE "$SCHEDULE_WINDOW_KEY"
            log 'Wi-Fi schedule: user manually enabled Wi-Fi, skipping this window'
          else
            SCHEDULE_BLOCKED=1
          fi
          return
          ;;
        OFF)
          if schedule_wifi_enabled; then
            schedule_save_marker OVERRIDE "$SCHEDULE_WINDOW_KEY"
            log 'Wi-Fi schedule: user manually enabled Wi-Fi, skipping this window'
          else
            SCHEDULE_BLOCKED=1
          fi
          return
          ;;
      esac
    fi
    if schedule_wifi_enabled; then
      if cmd wifi set-wifi-enabled disabled >/dev/null 2>&1; then
        sleep 1
        if ! schedule_wifi_enabled; then
          schedule_save_marker OFF "$SCHEDULE_WINDOW_KEY"
          SCHEDULE_BLOCKED=1
          log "Wi-Fi schedule: OFF at $SCHEDULE_WINDOW_KEY"
          return
        fi
      fi
      log 'Wi-Fi schedule: could not disable Wi-Fi; retrying'
      return
    fi
    if [ "$marker_type" = OFF ]; then
      schedule_save_marker OFF "$SCHEDULE_WINDOW_KEY"
    else
      schedule_save_marker MANUAL "$SCHEDULE_WINDOW_KEY"
    fi
    SCHEDULE_BLOCKED=1
    return
  fi

  if [ "$marker_type" = OFF ] && ! schedule_wifi_enabled; then
    if ! cmd wifi set-wifi-enabled enabled >/dev/null 2>&1; then
      log 'Wi-Fi schedule: could not restore Wi-Fi; retrying'
      return
    fi
    sleep 1
    if ! schedule_wifi_enabled; then
      log 'Wi-Fi schedule: Wi-Fi ON not yet confirmed; retrying'
      return
    fi
    log 'Wi-Fi schedule: ON after scheduled OFF window'
  fi
  [ -f "$SCHEDULE_STATE" ] && rm -f "$SCHEDULE_STATE"
}
