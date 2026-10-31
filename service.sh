
#!/system/bin/sh

MODDIR=${0%/*}
LOG=/data/adb/wifi_smart_roam.log
APK="$MODDIR/manager.apk"
PACKAGE=com.soudi.wifiroam

# Start Wi-Fi roaming immediately when KernelSU launches
# this service. Do not wait for Android boot completion,
# companion APK installation, or an arbitrary delay.

echo "$(date '+%Y-%m-%d %H:%M:%S') Boot: starting roaming daemon immediately" >> "$LOG"

/system/bin/sh "$MODDIR/roam.sh" daemon >> "$LOG" 2>&1 &
ROAM_PID=$!

# Companion app operations can wait for Android to finish
# booting. They do not block the roaming daemon above.

while [ "$(getprop sys.boot_completed)" != 1 ]; do
  sleep 2
done

if [ -s "$APK" ]; then
  if [ -f "$MODDIR/.manager-install-pending" ] || \
     ! /system/bin/pm path --user 0 "$PACKAGE" >/dev/null 2>&1; then

    if /system/bin/sh "$MODDIR/install-app.sh" >> "$LOG" 2>&1; then
      rm -f "$MODDIR/.manager-install-pending"
    else
      echo "$(date '+%Y-%m-%d %H:%M:%S') Companion install retry failed" >> "$LOG"
    fi
  fi
fi

/system/bin/sh "$MODDIR/bridge.sh" daemon >> "$LOG" 2>&1 &

# Keep the service supervisor alive while roaming runs.
wait "$ROAM_PID"
