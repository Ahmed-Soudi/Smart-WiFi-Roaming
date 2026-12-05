#!/system/bin/sh

MODDIR=${0%/*}
LOG=/data/adb/wifi_smart_roam.log
APK="$MODDIR/manager.apk"
PACKAGE=com.soudi.wifiroam
SERVICE_LOCK=/data/adb/wifi_smart_roam.service.flock
LEGACY_SCAN_LOCK=/data/adb/wifi_smart_roam.lock
ROAM_PID=
BRIDGE_PID=

# Only one supervisor is allowed, even if service.sh runs twice.
# Linux releases this advisory lock automatically on process exit.
umask 077
exec 8>"$SERVICE_LOCK" || exit 1

if ! /system/bin/toybox flock -n 8; then
  echo "$(date '+%Y-%m-%d %H:%M:%S') Boot: duplicate service invocation ignored" >> "$LOG"
  exit 0
fi

cleanup() {
  trap - 0 HUP INT TERM
  [ -z "$BRIDGE_PID" ] || kill "$BRIDGE_PID" 2>/dev/null
  [ -z "$ROAM_PID" ] || kill "$ROAM_PID" 2>/dev/null
  exec 8>&-
}

trap cleanup 0
trap 'exit 0' HUP INT TERM

# The old mkdir-based lock was never automatically released after
# a crash. Retire that directory, but only if it is empty.
if [ -d "$LEGACY_SCAN_LOCK" ]; then
  if rmdir "$LEGACY_SCAN_LOCK" 2>/dev/null; then
    echo "$(date '+%Y-%m-%d %H:%M:%S') Boot: removed old stale scan lock directory" >> "$LOG"
  else
    echo "$(date '+%Y-%m-%d %H:%M:%S') Boot: old scan lock directory not empty, now ignored" >> "$LOG"
  fi
fi

# Start immediately rather than waiting for Android boot completion.
echo "$(date '+%Y-%m-%d %H:%M:%S') Boot: starting single roaming daemon immediately" >> "$LOG"

/system/bin/sh "$MODDIR/roam.sh" daemon 8>&- >> "$LOG" 2>&1 &
ROAM_PID=$!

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

/system/bin/sh "$MODDIR/bridge.sh" daemon 8>&- >> "$LOG" 2>&1 &
BRIDGE_PID=$!

wait "$ROAM_PID"
