
#!/system/bin/sh

MODDIR=${0%/*}
CONF=/data/adb/wifi_smart_roam.conf
STATE=/data/adb/wifi_smart_roam.last
LOCK=/data/adb/wifi_smart_roam.lock

log() {
  echo "$(date '+%Y-%m-%d %H:%M:%S') $*"
}

scan_candidates() {
  cmd wifi list-scan-results 2>/dev/null | awk '
    /^[[:space:]]*[0-9a-fA-F][0-9a-fA-F]:/ {
      b=$1
      freq=$2
      rssi=$3
      age=$4

      if (rssi !~ /^-[0-9]+$/ ||
          age !~ /^[0-9]+([.][0-9]+)?$/ ||
          age+0>45) next

      line=$0

      sub(/^[[:space:]]*[^[:space:]]+[[:space:]]+[^[:space:]]+[[:space:]]+[^[:space:]]+[[:space:]]+[^[:space:]]+[[:space:]]+/, "", line)
      sub(/[[:space:]]+\[.*/, "", line)
      sub(/[[:space:]]+$/, "", line)

      if (line=="" || line=="<unknown ssid>") next

      if (!(line in best) || rssi+0>best[line])
        best[line]=rssi+0
    }

    END {
      for (ssid in best)
        print ssid "\t" best[ssid]
    }
  '
}

saved_networks() {
  cmd wifi list-networks 2>/dev/null | awk '
    /^[[:space:]]*[0-9]+[[:space:]]/ {
      id=$1
      line=$0

      sub(/^[[:space:]]*[0-9]+[[:space:]]+/, "", line)
      sub(/[[:space:]]+(wpa2-psk|wpa3-sae|open|owe|wpa2-eap|wpa3-eap|wep|wapi-psk|wapi-cert)[^[:space:]]*[[:space:]]*$/, "", line)
      sub(/[[:space:]]+$/, "", line)

      if (line!="" && !(line in seen)) {
        seen[line]=1
        print line "\t" id
      }
    }
  '
}

check_once() {
  [ -f "$CONF" ] || return
  . "$CONF"

  [ "$ENABLED" = 1 ] ||
    [ "$AUTO_RECONNECT" = 1 ] || return

  status=$(cmd wifi status 2>/dev/null)
  echo "$status" | grep -q 'Wifi is enabled' || return

  current=$(printf '%s\n' "$status" |
    sed -n 's/.*Wifi is connected to "\([^"]*\)".*/\1/p' |
    head -n 1)

  connected=0
  [ -n "$current" ] && connected=1

  if [ "$connected" -eq 1 ] && [ "$ENABLED" != 1 ]; then
    return
  fi

  if [ "$connected" -eq 0 ] && [ "$AUTO_RECONNECT" != 1 ]; then
    return
  fi

  now=$(date +%s)
  last=0
  [ -f "$STATE" ] && read -r last < "$STATE"

  case "$last" in
    ''|*[!0-9]*) last=0 ;;
  esac

  [ $((now-last)) -ge "${COOLDOWN:-60}" ] || return

  cmd wifi start-scan >/dev/null 2>&1
  sleep 4

  scan=$(scan_candidates)
  [ -n "$scan" ] || {
    log 'No fresh scan results'
    return
  }

  saved=$(saved_networks)
  [ -n "$saved" ] || {
    log 'No saved networks returned'
    return
  }

  # Feed tagged rows through stdin rather than multiline awk -v.
  # U = current network
  # S = saved network
  # C = scan candidate

  choice=$(
    {
      printf 'U\t%s\n' "$current"

      printf '%s\n' "$saved" |
        while IFS= read -r line; do
          printf 'S\t%s\n' "$line"
        done

      printf '%s\n' "$scan" |
        while IFS= read -r line; do
          printf 'C\t%s\n' "$line"
        done

    } | awk -F '\t' \
      -v threshold="${THRESHOLD:-60}" \
      -v margin="${MARGIN_DBM:-10}" \
      -v connected="$connected" '

      BEGIN {
        minrssi=-100+(threshold/2)
      }

      $1=="U" {
        current=$2
        next
      }

      $1=="S" {
        if ($2!="" && $3 ~ /^[0-9]+$/)
          ids[$2]=$3

        next
      }

      $1=="C" {
        ssid=$2
        rssi=$3+0

        if (ssid in ids) {
          r[ssid]=rssi

          if (rssi>=minrssi &&
              (best=="" || rssi>br)) {
            best=ssid
            br=rssi
          }
        }
        next
      }

      END {
        if (best=="" || best==current) exit

        if (connected &&
            (!(current in r) ||
             br-r[current]<margin)) exit

        print ids[best] "\t" best "\t" br
      }
    '
  )

  [ -n "$choice" ] || return

  id=$(printf '%s' "$choice" | cut -f1)
  target=$(printf '%s' "$choice" | cut -f2)
  rssi=$(printf '%s' "$choice" | cut -f3)

  case "$id" in
    ''|*[!0-9]*)
      log 'Invalid target ID'
      return
      ;;
  esac

  echo "$now" > "$STATE"

  log "Connecting to saved '$target' (id=$id, scan RSSI=$rssi dBm; previous='$current')"

  CLASSPATH="$MODDIR/bin/classes.dex" \
    app_process -Xhidden-api-policy:disabled \
    /system/bin WifiConnect "$id" 2>&1

  sleep 5

  newstatus=$(cmd wifi status 2>/dev/null)

  if printf '%s\n' "$newstatus" |
     grep -Fq "Wifi is connected to \"$target\""; then
    log "SUCCESS: connected to '$target'"
  else
    log "NOT CONFIRMED: requested '$target'; inspect status/log"
  fi
}

if [ "$1" = once ]; then
  check_once

elif [ "$1" = daemon ]; then
  while true; do
    if mkdir "$LOCK" 2>/dev/null; then
      check_once
      rmdir "$LOCK" 2>/dev/null
    fi

    . "$CONF" 2>/dev/null
    sleep "${INTERVAL:-30}"
  done
fi
