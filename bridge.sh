
#!/system/bin/sh

MODDIR=${0%/*}
CONF=/data/adb/wifi_smart_roam.conf
LOG=/data/adb/wifi_smart_roam.log
URI=content://com.soudi.wifiroam.bridge

# A disabled, removed, or uninstalled module must stop initiating work.
module_is_active() {
  [ -f "$MODDIR/module.prop" ] &&
    [ ! -e "$MODDIR/disable" ] &&
    [ ! -e "$MODDIR/remove" ]
}


call_bridge() {
  method=$1
  shift

  /system/bin/content call --uri "$URI" \
    --method "$method" "$@" 2>/dev/null
}

report() {
  call_bridge report --arg "$1" >/dev/null
}

publish() {
  [ -f "$CONF" ] || return
  . "$CONF"

  call_bridge publish \
    --arg "${ENABLED:-1}:${AUTO_RECONNECT:-1}:${THRESHOLD:-60}:${INTERVAL:-30}:${COOLDOWN:-60}:${PAUSE_WHILE_CHARGING:-1}" \
    >/dev/null

  # New settings use a separate method for backward compatibility.
  call_bridge publishSchedule     --arg "${SCHEDULE_ENABLED:-0}:${SCHEDULE_MODE:-WEEKLY}:${SCHEDULE_DATE:-20261208}:${SCHEDULE_START:-2300}:${SCHEDULE_END:-0700}:${SCHEDULE_DAYS:-1111111}"     >/dev/null
}

set_config() {
  key=$1
  value=$2

  case "$key" in
    ENABLED|AUTO_RECONNECT|PAUSE_WHILE_CHARGING)
      case "$value" in
        0|1) ;;
        *) return 1 ;;
      esac
      ;;

    THRESHOLD)
      case "$value" in
        ''|*[!0-9]*) return 1 ;;
      esac

      [ "$value" -ge 1 ] &&
        [ "$value" -le 100 ] || return 1
      ;;

    INTERVAL)
      case "$value" in
        ''|*[!0-9]*) return 1 ;;
      esac

      [ "$value" -ge 10 ] &&
        [ "$value" -le 300 ] || return 1

      [ $((value % 5)) -eq 0 ] || return 1
      ;;

    COOLDOWN)
      case "$value" in
        ''|*[!0-9]*) return 1 ;;
      esac

      [ "$value" -ge 0 ] &&
        [ "$value" -le 300 ] || return 1

      [ $((value % 5)) -eq 0 ] || return 1
      ;;

    *)
      return 1
      ;;
  esac

  tmp="$CONF.tmp.bridge.$$"
  umask 077

  if grep -q "^$key=" "$CONF"; then
    sed "s/^$key=.*/$key=$value/" "$CONF" > "$tmp" ||
      return 1
  else
    cat "$CONF" > "$tmp" || return 1
    printf '%s=%s\n' "$key" "$value" >> "$tmp" ||
      return 1
  fi

  chmod 600 "$tmp" && mv -f "$tmp" "$CONF" || {
    rm -f "$tmp"
    return 1
  }

  return 0
}


set_schedule() {
  enabled=$1 mode=$2 sched_date=$3 sched_start=$4 sched_end=$5 sched_days=$6
  case "$enabled" in 0|1) ;; *) return 1 ;; esac
  case "$mode" in ONCE|WEEKLY) ;; *) return 1 ;; esac
  case "$sched_date" in [0-9][0-9][0-9][0-9][0-1][0-9][0-3][0-9]) ;; *) return 1 ;; esac
  case "$sched_start" in [0-2][0-9][0-5][0-9]) ;; *) return 1 ;; esac
  case "$sched_end" in [0-2][0-9][0-5][0-9]) ;; *) return 1 ;; esac
  [ "$sched_start" != "$sched_end" ] || return 1
  case "$sched_days" in [01][01][01][01][01][01][01]) ;; *) return 1 ;; esac
  [ "$mode" != WEEKLY ] || [ "$sched_days" != 0000000 ] || return 1
  tmp="$CONF.tmp.schedule.$"
  umask 077
  awk -F '=' '$1 !~ /^SCHEDULE_(ENABLED|MODE|DATE|START|END|DAYS)$/ { print }' "$CONF" > "$tmp" || {
    rm -f "$tmp"; return 1
  }
  printf 'SCHEDULE_ENABLED=%s\nSCHEDULE_MODE=%s\nSCHEDULE_DATE=%s\nSCHEDULE_START=%s\nSCHEDULE_END=%s\nSCHEDULE_DAYS=%s\n' \
    "$enabled" "$mode" "$sched_date" "$sched_start" "$sched_end" "$sched_days" >> "$tmp" || {
    rm -f "$tmp"; return 1
  }
  chmod 600 "$tmp" && mv -f "$tmp" "$CONF" || {
    rm -f "$tmp"; return 1
  }
}

process_command() {
  command=$1

  case "$command" in
    SCHEDULE:*)
      rest=${command#SCHEDULE:}
      previous_ifs=$IFS
      IFS=:
      set -- $rest
      IFS=$previous_ifs
      if [ "$#" -eq 6 ] && set_schedule "$@"; then
        echo "$(date '+%Y-%m-%d %H:%M:%S') Bridge: calendar schedule updated" >> "$LOG"
        report 'Wi-Fi calendar schedule saved.'
      else
        report 'Invalid Wi-Fi calendar schedule.'
      fi
      ;;
    SET:*)
      rest=${command#SET:}
      key=${rest%%:*}
      value=${rest#*:}

      if set_config "$key" "$value"; then
        echo "$(date '+%Y-%m-%d %H:%M:%S') Bridge: $key=$value" \
          >> "$LOG"
      else
        report "Could not save $key=$value"
      fi
      ;;

    CHECK)
      result=$(/system/bin/sh "$MODDIR/roam.sh" once 2>&1)

      [ -n "$result" ] ||
        result='Check completed. No eligible roaming switch was requested.'

      printf '%s\n' "$result" >> "$LOG"
      report "$result"
      ;;

    LOG)
      if [ -f "$LOG" ]; then
        report "$(tail -n 80 "$LOG" | tail -c 12000)"
      else
        report 'No log has been created yet.'
      fi
      ;;

    *)
      report 'Ignored an unrecognized bridge command.'
      ;;
  esac
}

if [ "$1" = daemon ]; then
  while module_is_active; do
    publish

    i=0

    while [ "$i" -lt 10 ]; do
      answer=$(call_bridge take)

      command=$(printf '%s\n' "$answer" |
        sed -n 's/.*command=\([^],} ]*\).*/\1/p' |
        head -n 1)

      case "$command" in
        ''|NONE) break ;;
      esac

      process_command "$command"
      i=$((i + 1))
    done

    publish
    sleep 2
  done
fi
