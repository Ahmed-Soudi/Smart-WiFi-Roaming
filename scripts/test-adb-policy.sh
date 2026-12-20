#!/usr/bin/env bash
set -euo pipefail
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin"
touch "$tmp/module.prop"
# Run the actual policy with only device paths and system flock redirected.
sed -e "s@/data/adb/wifi_smart_roam.adb@$tmp/adb@g" \
    -e 's@/system/bin/toybox flock@flock@g' adb-policy.sh > "$tmp/adb-policy.sh"
export TEST_STATE="$tmp"
export PATH="$tmp/bin:$PATH"
cat > "$tmp/bin/cmd" <<'MOCK'
#!/bin/sh
[ "$*" = "wifi status" ] && cat "$TEST_STATE/wifi"
MOCK
cat > "$tmp/bin/settings" <<'MOCK'
#!/bin/sh
case "$*" in
  'get global adb_wifi_enabled') cat "$TEST_STATE/native" ;;
  'put global adb_wifi_enabled 0'|'put global adb_wifi_enabled 1') printf '%s\n' "$4" > "$TEST_STATE/native" ;;
  *) exit 1 ;;
esac
MOCK
chmod +x "$tmp/bin/"*
policy() { bash "$tmp/adb-policy.sh" "$@"; }
connect() { printf 'Wifi is enabled\nWifi is connected to "%s"\nWifiInfo: SSID: "%s", BSSID: %s, RSSI: -48\n' "$1" "$1" "$2" > "$tmp/wifi"; }
native() { test "$(cat "$tmp/native")" = "$1"; }
echo 1 > "$tmp/native"
connect Home aa:bb:cc:11:22:33
policy apply
native 1
test "$(policy state)" = '0;;aabbcc112233:SG9tZQ==;MANUAL'
policy select aabbcc112233
native 1
policy enable 1
native 1
connect Home aa:bb:cc:11:22:44
policy apply
native 0
# A spoofed or same-named AP is not inherently trusted.
if policy select aabbcc112255; then echo 'accepted unknown AP' >&2; exit 1; fi
policy select aabbcc112233,aabbcc112244
native 1
printf 'Wifi is disconnected\n' > "$tmp/wifi"
policy apply
native 0
connect Home aa:bb:cc:11:22:33
policy apply
native 1
# Config survives a stop/restart and two approved APs remain selectable.
policy stop
native 0
policy apply
native 1
policy select aabbcc112244
native 0
connect Home aa:bb:cc:11:22:44
policy apply
native 1
policy enable 0
native 0
echo 1 > "$tmp/native"
policy apply
native 1
policy select ""
native 1
touch "$tmp/disable"
if policy enable 1; then echo 'managed ADB while module disabled' >&2; exit 1; fi
echo 'PASS: trusted BSSID selection, untrusted AP, disconnect/reconnect, persistence, manual mode, module disabled'
