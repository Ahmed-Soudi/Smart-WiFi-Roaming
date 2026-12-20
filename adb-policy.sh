#!/system/bin/sh
# Native Android TLS wireless debugging. No legacy TCP listener or key edits.
MODDIR=${0%/*}
CFG=/data/adb/wifi_smart_roam.adb
STATUS=/data/adb/wifi_smart_roam.adb.status
LOCK=/data/adb/wifi_smart_roam.adb.flock

valid_id() {
  printf '%s\n' "$1" | grep -Eq '^[0-9a-f]{12}$' &&
    [ "$1" != 000000000000 ] && [ "$1" != 020000000000 ] &&
    [ "$1" != ffffffffffff ]
}

active() {
  [ -f "$MODDIR/module.prop" ] &&
    [ ! -e "$MODDIR/disable" ] && [ ! -e "$MODDIR/remove" ]
}

enabled() {
  if [ -f "$CFG" ] && [ "$(head -n 1 "$CFG")" = 1 ]; then
    echo 1
  else
    echo 0
  fi
}

entries() {
  [ ! -f "$CFG" ] || sed -n '2,$p' "$CFG" |
    grep -E '^[0-9a-f]{12}:[A-Za-z0-9+/=]{1,256}$' || :
}

write_config() {
  umask 077
  tmp="$CFG.tmp.$$"
  { printf '%s\n' "$1"; printf '%s\n' "$2" | sed '/^$/d'; } > "$tmp" &&
    chmod 600 "$tmp" && mv -f "$tmp" "$CFG" || {
      rm -f "$tmp"; return 1
    }
}

read_current() {
  current=
  wifi_status=$(cmd wifi status 2>/dev/null) || return 0
  ssid=$(printf '%s\n' "$wifi_status" |
    sed -n 's/^Wifi is connected to "\(.*\)"$/\1/p' | head -n 1)
  [ -n "$ssid" ] || return 0
  bssid=$(printf '%s\n' "$wifi_status" |
    sed -n 's/.*BSSID: *\([0-9A-Fa-f:]*\).*/\1/p' |
    head -n 1 | tr -d ':' | tr 'A-F' 'a-f')
  valid_id "$bssid" || return 0
  label=$(printf '%s' "$ssid" | base64 | tr -d '\r\n')
  [ -n "$label" ] && current="$bssid:$label"
}

set_native() {
  old=$(settings get global adb_wifi_enabled 2>/dev/null)
  [ "$old" = "$1" ] || settings put global adb_wifi_enabled "$1" >/dev/null
}

apply_policy() {
  active || return 1
  read_current
  mode=MANUAL
  if [ "$(enabled)" = 1 ]; then
    id=${current%%:*}
    if [ -n "$id" ] && entries | grep -q "^$id:"; then
      mode=TRUSTED
      set_native 1 || mode=ERROR
    else
      mode=BLOCKED
      set_native 0 || mode=ERROR
    fi
  fi
  umask 077
  tmp="$STATUS.tmp.$$"
  saved=$(entries | tr '\n' ',' | sed 's/,$//')
  printf '%s;%s;%s;%s\n' "$(enabled)" "$saved" "$current" "$mode" > "$tmp" &&
    mv -f "$tmp" "$STATUS"
}

case "$1" in
  state)
    # Read cached identity only. The existing bridge timer never scans or
    # queries the Wi-Fi service for ADB.
    if [ -r "$STATUS" ]; then cat "$STATUS"; else printf '%s\n' '0;;;WAITING'; fi
    exit 0
    ;;
esac

umask 077
exec 7>"$LOCK" || exit 1
/system/bin/toybox flock 7 7>&7 || exit 1

case "$1" in
  apply) apply_policy ;;
  enable)
    active || exit 1
    case "$2" in 0|1) ;; *) exit 1 ;; esac
    previous=$(enabled)
    if [ "$previous" = 1 ] && [ "$2" = 0 ]; then
      set_native 0 || exit 1
    fi
    write_config "$2" "$(entries)" || exit 1
    apply_policy
    ;;
  select)
    active || exit 1
    read_current
    ids=$2
    [ "${#ids}" -le 1024 ] || exit 1
    case "$ids" in *[!0-9a-f,]*) exit 1 ;; esac
    old_entries=$(entries)
    selected=
    if [ -n "$ids" ]; then
      previous_ifs=$IFS
      IFS=,
      set -- $ids
      IFS=$previous_ifs
      for id in "$@"; do
        valid_id "$id" || exit 1
        entry=$(printf '%s\n' "$old_entries" | grep "^$id:" | head -n 1)
        if [ "${current%%:*}" = "$id" ]; then entry=$current; fi
        [ -n "$entry" ] || exit 1
        if ! printf '%s\n' "$selected" | grep -q "^$id:"; then
          selected=$(printf '%s\n%s' "$selected" "$entry")
        fi
      done
    fi
    write_config "$(enabled)" "$selected" || exit 1
    apply_policy
    ;;
  stop)
    # On module disable/removal, only turn off ADB if managed by this feature.
    if [ "$(enabled)" = 1 ]; then set_native 0; fi
    rm -f "$STATUS"
    ;;
  *) exit 1 ;;
esac
