#!/system/bin/sh

PACKAGE=com.soudi.wifiroam
ACTIVITY=com.soudi.wifiroam/.MainActivity

if /system/bin/pm path --user 0 "$PACKAGE" >/dev/null 2>&1; then
  echo 'Opening Smart Wi-Fi Roaming settings...'
  /system/bin/am start --user 0 -n "$ACTIVITY"
else
  echo 'Companion app not installed yet.'
  echo 'Reboot to retry installation.'
  echo 'Check /data/adb/wifi_smart_roam.log if installation fails.'
fi