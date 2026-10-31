#!/system/bin/sh
MODDIR=${0%/*}
CONF=/data/adb/wifi_smart_roam.conf
STATE=/data/adb/wifi_smart_roam.last
LOCK=/data/adb/wifi_smart_roam.lock
log() { echo "$(date '+%Y-%m-%d %H:%M:%S') $*"; }
# Wi-Fi CLI format: BSSID Frequency RSSI Age(sec) SSID Flags
# Only accept fresh, named entries with a recognized BSSID.
scan_candidates() {
  cmd wifi list-scan-results 2>/dev/null | awk '
    /^[[:space:]]*[0-9a-fA-F][0-9a-fA-F]:/ {
      b=$1; freq=$2; rssi=$3; age=$4
      if (rssi !~ /^-[0-9]+$/ || age !~ /^[0-9]+([.][0-9]+)?$/ || age+0>45) next
      # Remove fixed prefix and trailing flags; preserve SSID spaces.
      line=$0
      sub(/^[[:space:]]*[^[:space:]]+[[:space:]]+[^[:space:]]+[[:space:]]+[^[:space:]]+[[:space:]]+[^[:space:]]+[[:space:]]+/, "", line)
      sub(/[[:space:]]+\[.*/, "", line)
      sub(/[[:space:]]+$/, "", line)
      if (line=="" || line=="<unknown ssid>") next
      if (!(line in best) || rssi+0>best[line]) best[line]=rssi+0
    }
    END {for (ssid in best) print ssid "\t" best[ssid]}
  '
}
# Saved-network listing uses first field ID and last field security; preserve SSID spaces.
saved_networks() {
  cmd wifi list-networks 2>/dev/null | awk '
    /^[[:space:]]*[0-9]+[[:space:]]/ {
      id=$1; line=$0
      sub(/^[[:space:]]*[0-9]+[[:space:]]+/, "", line)
      sub(/[[:space:]]+(wpa2-psk|wpa3-sae|open|owe|wpa2-eap|wpa3-eap|wep|wapi-psk|wapi-cert)[^[:space:]]*[[:space:]]*$/, "", line)
      sub(/[[:space:]]+$/, "", line)
      if (line!="" && !(line in seen)) { seen[line]=1; print line "\t" id }
    }
  '
}
check_once() {
  [ -f "$CONF" ] || return
  . "$CONF"
  [ "$ENABLED" = 1 ] || [ "$AUTO_RECONNECT" = 1 ] || return
  status=$(cmd wifi status 2>/dev/null)
  echo "$status" | grep -q 'Wifi is enabled' || return
  current=$(printf '%s\n' "$status" | sed -n 's/.*Wifi is connected to "\([^"]*\)".*/\1/p' | head -n 1)
  connected=0; [ -n "$current" ] && connected=1
  if [ "$connected" -eq 1 ] && [ "$ENABLED" != 1 ]; then return; fi
  if [ "$connected" -eq 0 ] && [ "$AUTO_RECONNECT" != 1 ]; then return; fi
  now=$(date +%s)
  last=0; [ -f "$STATE" ] && read -r last < "$STATE"
  case "$last" in ''|*[!0-9]*) last=0;; esac
  [ $((now-last)) -ge "${COOLDOWN:-60}" ] || return
  cmd wifi start-scan >/dev/null 2>&1
  sleep 4
  scan=$(scan_candidates)
  [ -n "$scan" ] || { log 'No fresh scan results'; return; }
  saved=$(saved_networks)
  [ -n "$saved" ] || { log 'No saved networks returned'; return; }
  # Join scan and saved entries by exact SSID. Compare fresh RSSI values only.
  choice=$(printf '%s\n' "$scan" | awk -F '\t' -v saved="$saved" -v current="$current" -v threshold="${THRESHOLD:-60}" -v margin="${MARGIN_DBM:-10}" -v connected="$connected" '
    BEGIN {
      n=split(saved,lines,"\n")
      for(i=1;i<=n;i++){split(lines[i],a,"\t"); if(a[1]!="") ids[a[1]]=a[2]}
      # Percentage convention: -100 dBm = 0%, -50 dBm = 100% (clamped).
      minrssi=-100+(threshold/2)
    }
    { if ($1 in ids) {r[$1]=$2+0; if($2+0>=minrssi && (best=="" || $2+0>br)) {best=$1; br=$2+0}} }
    END {
      if(best=="" || best==current) exit
      if(connected && (!(current in r) || br-r[current]<margin)) exit
      print ids[best] "\t" best "\t" br
    }
  ')
  [ -n "$choice" ] || return
  id=$(printf '%s' "$choice" | cut -f1)
  target=$(printf '%s' "$choice" | cut -f2)
  rssi=$(printf '%s' "$choice" | cut -f3)
  case "$id" in ''|*[!0-9]*) log 'Invalid target ID'; return;; esac
  # Record cooldown before requesting connection to avoid rapid retries.
  echo "$now" > "$STATE"
  log "Connecting to saved '$target' (id=$id, scan RSSI=$rssi dBm; previous='$current')"
  CLASSPATH="$MODDIR/bin/classes.dex" app_process -Xhidden-api-policy:disabled /system/bin WifiConnect "$id" 2>&1
  sleep 5
  newstatus=$(cmd wifi status 2>/dev/null)
  if printf '%s\n' "$newstatus" | grep -Fq "Wifi is connected to \"$target\""; then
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
