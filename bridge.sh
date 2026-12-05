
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

process_command() {
  command=$1

  case "$command" in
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
