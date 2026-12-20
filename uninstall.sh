#!/system/bin/sh

# The root manager runs this when the module is actually removed.
# Unrooting without removing the module can bypass this script.
# Remove only the obsolete legacy directory, and only if empty.
rmdir /data/adb/wifi_smart_roam.lock 2>/dev/null || :

# Keep /data/adb/wifi_smart_roam.conf, .last, and .log so settings
# and diagnostics survive reroot and reinstall.
# Do not unlink *.flock files: deleting a held inode can let two
# concurrent processes acquire separate locks. Linux automatically
# releases these locks when the processes terminate or at reboot.
# Keep the companion APK; without the module it reports unavailable.
MODDIR=${0%/*}
[ ! -f "$MODDIR/adb-policy.sh" ] || /system/bin/sh "$MODDIR/adb-policy.sh" stop
exit 0
