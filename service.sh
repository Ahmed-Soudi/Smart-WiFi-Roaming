#!/system/bin/sh

MODDIR=${0%/*}
LOG=/data/adb/wifi_smart_roam.log
APK="$MODDIR/manager.apk"

while [ "$(getprop sys.boot_completed)" != 1 ]; do
  sleep 5
done

sleep 10

if [ -s "$APK" ]; then
  if [ -f "$MODDIR/.manager-install-pending" ] || \
     ! /system/bin/pm path --user 0 com.soudi.wifiroam >/dev/null 2>&1; then

    result=$(/system/bin/pm install -r --user 0 "$APK" 2>&1)

    case "$result" in
      *Success*)
        rm -f "$MODDIR/.manager-install-pending"
        echo "$(date '+%Y-%m-%d %H:%M:%S') Companion APK installed" >> "$LOG"
        ;;
      *)
        echo "$(date '+%Y-%m-%d %H:%M:%S') Companion APK install failed: $result" >> "$LOG"
        ;;
    esac
  fi
fi

sleep 5

exec /system/bin/sh "$MODDIR/roam.sh" daemon >> "$LOG" 2>&1