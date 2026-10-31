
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

    if /system/bin/sh "$MODDIR/install-app.sh" >> "$LOG" 2>&1; then
      rm -f "$MODDIR/.manager-install-pending"
    else
      echo "$(date '+%Y-%m-%d %H:%M:%S') Companion install retry failed" \
        >> "$LOG"
    fi
  fi
fi

sleep 5

/system/bin/sh "$MODDIR/bridge.sh" daemon >> "$LOG" 2>&1 &

exec /system/bin/sh "$MODDIR/roam.sh" daemon >> "$LOG" 2>&1
