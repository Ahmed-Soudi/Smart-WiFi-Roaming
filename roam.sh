
#!/system/bin/sh

MODDIR=${0%/*}
CONF=/data/adb/wifi_smart_roam.conf
STATE=/data/adb/wifi_smart_roam.last
LOCK=/data/adb/wifi_smart_roam.scan.flock
POWER_PAUSED=0
FORCE_SCAN=0
LAST_WEAK_SCAN_AT=0
LAST_WEAK_SCAN_RSSI=0
LAST_WEAK_SCAN_SSID=
WEAK_SCAN_BACKOFF=20
BOOT_RECONNECT_PENDING=0
BOOT_RECONNECT_DEADLINE=0
BOOT_RECONNECT_LOGGED=0

# A disabled, removed, or uninstalled module must stop initiating work.
module_is_active() {
  [ -f "$MODDIR/module.prop" ] &&
    [ ! -e "$MODDIR/disable" ] &&
    [ ! -e "$MODDIR/remove" ]
}

log() {
  echo "$(date '+%Y-%m-%d %H:%M:%S') $*"
}


# Detect connected external power (AC, USB or wireless).
# Fall back to kernel battery status during early boot.
is_charging() {
  battery_info=$(dumpsys battery 2>/dev/null)

  if [ -n "$battery_info" ]; then
    if printf '%s\n' "$battery_info" |
       grep -Eiq '^[[:space:]]*(AC|USB|Wireless|Dock) powered:[[:space:]]*true[[:space:]]*$'; then
      return 0
    fi

    if printf '%s\n' "$battery_info" |
       grep -Eiq '^[[:space:]]*(AC|USB|Wireless|Dock) powered:[[:space:]]*false[[:space:]]*$'; then
      return 1
    fi
  fi

  if [ -r /sys/class/power_supply/battery/status ]; then
    IFS= read -r battery_status < /sys/class/power_supply/battery/status
    case "$battery_status" in
      Charging|Full) return 0 ;;
      Discharging|Not\ charging) return 1 ;;
    esac
  fi

  # Unknown charging state: retain the existing roaming behavior.
  return 1
}


# The FIRST auto-reconnect after real device boot is permitted while
# charging. This exception ends when Wi-Fi connects or grace expires.
# A later module restart cannot manufacture a new boot grace period.
boot_reconnect_exempt() {
  [ "${BOOT_RECONNECT_PENDING:-0}" = 1 ] || return 1
  [ "${AUTO_RECONNECT:-0}" = 1 ] || return 1

  boot_up=$(uptime_seconds)
  if [ "$boot_up" -ge "${BOOT_RECONNECT_DEADLINE:-0}" ]; then
    BOOT_RECONNECT_PENDING=0
    log 'BOOT: reconnect window expired; normal charging pause applies'
    return 1
  fi

  boot_status=$(cmd wifi status 2>/dev/null)
  if printf '%s\n' "$boot_status" |
     grep -Fq 'Wifi is connected to "'; then
    BOOT_RECONNECT_PENDING=0
    log 'BOOT: Wi-Fi connected; normal charging pause restored'
    return 1
  fi

  # Wi-Fi explicitly OFF is never enabled by this exemption.
  printf '%s\n' "$boot_status" | grep -q 'Wifi is enabled' || return 1

  if [ "$BOOT_RECONNECT_LOGGED" != 1 ]; then
    log 'BOOT: charger exemption active for first auto-reconnect only'
    BOOT_RECONNECT_LOGGED=1
  fi
  return 0
}

pause_if_charging() {
  # Power-bank override: setting OFF bypasses all charger checks.
  if [ "${PAUSE_WHILE_CHARGING:-1}" != 1 ]; then
    if [ "$POWER_PAUSED" = 1 ]; then
      log 'RESUMED: charging pause disabled; Wi-Fi roaming is active again'
    fi
    POWER_PAUSED=0
    return 1
  fi

  if is_charging; then
    # Only a disconnected boot-time auto-reconnect bypasses charging.
    if boot_reconnect_exempt; then
      POWER_PAUSED=0
      return 1
    fi

    if [ "$POWER_PAUSED" != 1 ]; then
      log 'PAUSED: charger connected; skipping Wi-Fi scans and switches (Wi-Fi stays on)'
    fi
    POWER_PAUSED=1
    return 0
  fi

  if [ "$POWER_PAUSED" = 1 ]; then
    log 'RESUMED: charger disconnected; Wi-Fi roaming is active again'
  fi
  POWER_PAUSED=0
  return 1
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

# Confirm the actual Android Wi-Fi connection.
connected_to_target() {
  cmd wifi status 2>/dev/null |
    grep -Fq "Wifi is connected to \"$1\""
}

# Monotonic boot time avoids clock jumps after time sync.
uptime_seconds() {
  read -r up remaining < /proc/uptime
  printf '%s\n' "${up%%.*}"
}

check_once() {
  module_is_active || return
  [ -f "$CONF" ] || return
  . "$CONF"

  # Pause roaming and auto-reconnect while charging.
  if pause_if_charging; then
    return
  fi

  [ "$ENABLED" = 1 ] ||
    [ "$AUTO_RECONNECT" = 1 ] || return

  status=$(cmd wifi status 2>/dev/null)

  printf '%s\n' "$status" |
    grep -q 'Wifi is enabled' || return

  current=$(printf '%s\n' "$status" |
    sed -n 's/.*Wifi is connected to "\([^"]*\)".*/\1/p' |
    head -n 1)

  connected=0
  [ -n "$current" ] && connected=1

  if [ "$connected" -eq 1 ] &&
     [ "$ENABLED" != 1 ]; then
    return
  fi

  if [ "$connected" -eq 0 ] &&
     [ "$AUTO_RECONNECT" != 1 ]; then
    return
  fi

  # Cooldown prevents switching away from an existing
  # connection. It NEVER blocks Auto reconnect when
  # the phone is completely disconnected.

  if [ "$connected" -eq 1 ]; then
    now=$(date +%s)
    last=0

    [ -f "$STATE" ] &&
      read -r last < "$STATE"

    case "$last" in
      ''|*[!0-9]*) last=0 ;;
    esac

    cooldown=${COOLDOWN:-60}

    case "$cooldown" in
      ''|*[!0-9]*) cooldown=60 ;;
    esac

    elapsed=$((now-last))

    if [ "$elapsed" -ge 0 ] &&
       [ "$elapsed" -lt "$cooldown" ]; then

      remaining=$((cooldown-elapsed))

      log "Cooldown active: ${remaining}s remaining since last CONFIRMED switch"
      return
    fi
  else
    cooldown=${COOLDOWN:-60}
  fi


  # Read the connected network's RSSI without requesting a radio scan.
  # The existing percentage threshold also determines when to scan.
  # A manual check bypasses this energy-saving gate.
  if [ "$connected" -eq 1 ] && [ "$FORCE_SCAN" != 1 ]; then
    current_rssi=$(printf '%s\n' "$status" |
      sed -n '/^[[:space:]]*WifiInfo:/s/.*RSSI: *\(-[0-9][0-9]*\).*/\1/p' |
      head -n 1)

    # Fall back to normal scanning when Android cannot supply RSSI.
    if [ -n "$current_rssi" ]; then
      min_current_rssi=$((-100 + ${THRESHOLD:-60} / 2))

      if [ "$current_rssi" -ge "$min_current_rssi" ]; then
        LAST_WEAK_SCAN_AT=0
        LAST_WEAK_SCAN_SSID=
        return
      fi

      now_up=$(uptime_seconds)

      # Changing networks always permits the first weak-signal scan.
      if [ "$current" != "$LAST_WEAK_SCAN_SSID" ]; then
        LAST_WEAK_SCAN_AT=0
        LAST_WEAK_SCAN_SSID="$current"
      fi

      # Reduce repeated scans in weak coverage unless RSSI worsens
      # another 5 dBm or the backoff interval has elapsed.
      if [ "$LAST_WEAK_SCAN_AT" -gt 0 ] &&
         [ "$now_up" -ge "$LAST_WEAK_SCAN_AT" ] &&
         [ $((now_up-LAST_WEAK_SCAN_AT)) -lt "$WEAK_SCAN_BACKOFF" ] &&
         [ "$current_rssi" -gt $((LAST_WEAK_SCAN_RSSI-5)) ]; then
        return
      fi

      LAST_WEAK_SCAN_AT=$now_up
      LAST_WEAK_SCAN_RSSI=$current_rssi
    fi
  fi

  # Full scan only when disconnected, weak, RSSI unavailable,
  # or explicitly requested from the app.
  cmd wifi start-scan >/dev/null 2>&1
  sleep 4

  # Module removal/disable might have happened mid-scan.
  module_is_active || return

  # Charger may have been connected while the scan was in progress.
  if pause_if_charging; then
    return
  fi

  scan=$(scan_candidates)

  [ -n "$scan" ] || {
    log 'No fresh scan results'
    return
  }

  saved=$(saved_networks)

  [ -n "$saved" ] || {
    log 'No saved networks returned (Wi-Fi may still be starting)'
    return
  }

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

  # Never initiate a new request after module removal/disable.
  module_is_active || return

  # Final power check before asking Android to connect.
  if pause_if_charging; then
    return
  fi

  log "Attempting saved network '$target' (id=$id, scan RSSI=$rssi dBm; previous='$current')"

  # A connection request does NOT activate cooldown.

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

  # Allow Android time to associate and authenticate.
  # Only the actual reported connection confirms success.

  probe=0

  while [ "$probe" -lt 9 ]; do
    if connected_to_target "$target"; then
      success_time=$(date +%s)

      # Record cooldown ONLY after confirmed success.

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

  # Failed connection: no new cooldown.
  log "FAILED / NOT CONFIRMED: '$target' not connected; NO cooldown started"

  return 1
}


# File-descriptor locks are automatically released on process exit,
# crash, root removal, and reboot. Files can persist harmlessly.
run_locked_check() {
  umask 077
  exec 9>"$LOCK" || {
    log 'ERROR: Cannot open scan lock file'
    return 1
  }

  # Android mksh marks exec-opened FDs close-on-exec.
  # The 9>&9 redirection explicitly passes FD 9 to toybox for this call.
  if ! /system/bin/toybox flock -n 9 9>&9; then
    exec 9>&-
    if [ "$1" = once ]; then
      printf '%s\n' 'Roaming scan is already in progress.'
    fi
    return 0
  fi

  check_once
  check_result=$?

  exec 9>&-
  return "$check_result"
}

if [ "$1" = once ]; then
  FORCE_SCAN=1
  run_locked_check once

elif [ "$1" = daemon ]; then
  . "$MODDIR/schedule.sh"
  log 'Roaming daemon started; first check runs immediately when Wi-Fi is ready'

  startup_uptime=$(uptime_seconds)

  # Grace lasts for five minutes after early startup, or until Wi-Fi connects.
  # Do not grant it for a late restart hours after boot.
  if [ "$startup_uptime" -lt 600 ]; then
    BOOT_RECONNECT_PENDING=1
    BOOT_RECONNECT_DEADLINE=$((startup_uptime + 300))
  fi

  while module_is_active; do
    schedule_tick
    if [ "$SCHEDULE_BLOCKED" != 1 ]; then
      run_locked_check daemon
    fi

    . "$CONF" 2>/dev/null
    sleep_seconds=${INTERVAL:-30}

    # During the first two minutes after startup,
    # retry quickly if Auto reconnect is enabled and
    # the phone is still disconnected.
    #
    # Wi-Fi enabled but disconnected: retry after 5s.
    # Android still booting: check readiness after 3s.
    # Already connected: use normal configured interval.

    up_now=$(uptime_seconds)

    if [ "$POWER_PAUSED" != 1 ] &&
       [ "$AUTO_RECONNECT" = 1 ] &&
       [ $((up_now-startup_uptime)) -lt 120 ]; then

      status=$(cmd wifi status 2>/dev/null)

      if printf '%s\n' "$status" |
         grep -Fq 'Wifi is connected to "'; then

        : # Connected: use the normal interval.

      elif printf '%s\n' "$status" |
           grep -q 'Wifi is enabled'; then

        sleep_seconds=5

      elif [ "$(getprop sys.boot_completed)" != 1 ]; then

        sleep_seconds=3
      fi
    fi

    if [ "$SCHEDULE_BLOCKED" = 1 ] && [ "$sleep_seconds" -lt 30 ]; then
      sleep_seconds=30
    fi
    sleep "$sleep_seconds"
  done

  log "Roaming daemon exited: module disabled or removed"
fi
