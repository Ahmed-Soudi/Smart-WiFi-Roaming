#!/system/bin/sh

MODDIR=${0%/*}
LOG=/data/adb/wifi_smart_roam.log
APK="$MODDIR/manager.apk"
PACKAGE=com.soudi.wifiroam
SERVICE_LOCK=/data/adb/wifi_smart_roam.service.flock
LEGACY_SCAN_LOCK=/data/adb/wifi_smart_roam.lock
ROAM_PID=
BRIDGE_PID=
ADB_PID=

# A disabled, removed, or uninstalled module must stop initiating work.
module_is_active() {
  [ -f "$MODDIR/module.prop" ] &&
    [ ! -e "$MODDIR/disable" ] &&
    [ ! -e "$MODDIR/remove" ]
}


# Do not launch a module already disabled/queued for removal.
module_is_active || exit 0

# Only one supervisor is allowed, even if service.sh runs twice.
# Linux releases this advisory lock automatically on process exit.
umask 077
exec 8>"$SERVICE_LOCK" || exit 1

# Android mksh makes exec-opened descriptors private by default.
# Explicitly pass FD 8 to toybox while keeping it held by this shell.
if ! /system/bin/toybox flock -n 8 8>&8; then
  echo "$(date '+%Y-%m-%d %H:%M:%S') Boot: duplicate service invocation ignored" >> "$LOG"
  exit 0
fi

cleanup() {
  trap - 0 HUP INT TERM
  [ -z "$ADB_PID" ] || kill "$ADB_PID" 2>/dev/null
  [ -z "$BRIDGE_PID" ] || kill "$BRIDGE_PID" 2>/dev/null
  [ -z "$ROAM_PID" ] || kill "$ROAM_PID" 2>/dev/null
  /system/bin/sh "$MODDIR/adb-policy.sh" stop 8>&- >> "$LOG" 2>&1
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
  module_is_active || exit 0
  sleep 2
done

module_is_active || exit 0

# Apply once even if Samsung's receiver registration fails. Subsequent
# changes are handled by Android network broadcasts, not a timer.
/system/bin/sh "$MODDIR/adb-policy.sh" apply 8>&- >> "$LOG" 2>&1
CLASSPATH="$MODDIR/bin/classes.dex" /system/bin/app_process -Xhidden-api-policy:disabled \
  /system/bin AdbWifiEvents "$MODDIR/adb-policy.sh" 8>&- >> "$LOG" 2>&1 &
ADB_PID=$!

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

if module_is_active; then
  /system/bin/sh "$MODDIR/bridge.sh" daemon 8>&- >> "$LOG" 2>&1 &
  BRIDGE_PID=$!
fi

wait "$ROAM_PID"
