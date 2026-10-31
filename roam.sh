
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

# Only Android's reported connection status confirms success.
connected_to_target() {
  cmd wifi status 2>/dev/null |
    grep -Fq "Wifi is connected to \"$1\""
}

check_once() {
  [ -f "$CONF" ] || return
  . "$CONF"

  [ "$ENABLED" = 1 ] ||
    [ "$AUTO_RECONNECT" = 1 ] || return

  status=$(cmd wifi status 2>/dev/null)
  printf '%s\n' "$status" | grep -q 'Wifi is enabled' || return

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

  # STATE stores the LAST CONFIRMED SUCCESS, not the last attempt.
  now=$(date +%s)
  last=0
  [ -f "$STATE" ] && read -r last < "$STATE"

  case "$last" in
    ''|*[!0-9]*) last=0 ;;
  esac

  cooldown=${COOLDOWN:-60}

  case "$cooldown" in
    ''|*[!0-9]*) cooldown=60 ;;
  esac

  elapsed=$((now-last))

  if [ "$elapsed" -lt "$cooldown" ]; then
    remaining=$((cooldown-elapsed))
    log "Cooldown active: ${remaining}s remaining since last CONFIRMED switch"
    return
  fi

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

  # Tagged records prevent multiline awk argument errors.
  # U = current SSID
  # S = saved SSID and network ID
  # C = candidate SSID and RSSI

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

  log "Attempting saved network '$target' (id=$id, scan RSSI=$rssi dBm; previous='$current')"

  # Request a connection. This does NOT activate the cooldown.
  helper_output=$(
    CLASSPATH="$MODDIR/bin/classes.dex" \
      app_process -Xhidden-api-policy:disabled \
      /system/bin WifiConnect "$id" 2>&1
  )

  helper_result=$?

  [ -z "$helper_output" ] ||
    log "WifiConnect: $helper_output"

  [ "$helper_result" -eq 0 ] ||
    log "WifiConnect returned exit code $helper_result; verifying actual Wi-Fi status"

  # Wait up to approximately 16 seconds for Android to connect.
  # Only a confirmed connection counts as success.
  probe=0

  while [ "$probe" -lt 9 ]; do
    if connected_to_target "$target"; then
      success_time=$(date +%s)

      # The cooldown begins HERE, after confirmed success.
      if printf '%s\n' "$success_time" > "$STATE"; then
        log "SUCCESS: connected to '$target'; ${cooldown}s cooldown starts now"
      else
        log "SUCCESS: connected to '$target', but failed to save cooldown timestamp"
      fi

      return 0
    fi

    probe=$((probe + 1))
    [ "$probe" -lt 9 ] && sleep 2
  done

  # Failure: NEVER update the cooldown timestamp.
  # The next scheduled check may retry.
  log "FAILED / NOT CONFIRMED: '$target' not connected; NO cooldown started"
  return 1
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
