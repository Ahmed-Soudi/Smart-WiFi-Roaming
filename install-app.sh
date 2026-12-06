#!/system/bin/sh

MODDIR=${0%/*}
APK="$MODDIR/manager.apk"

[ -s "$APK" ] || {
  echo '! Companion APK missing'
  exit 1
}

# A normal same-certificate Android upgrade preserves the launcher icon,
# home-screen shortcut, and app-local data.
result=$(/system/bin/pm install -r --user 0 "$APK" 2>&1)

case "$result" in
  *Success*)
    echo '- Companion installed or upgraded in place (shortcuts preserved)'
    exit 0
    ;;

  *INSTALL_FAILED_UPDATE_INCOMPATIBLE*)
    # SAFETY: Never silently uninstall an app with a different signature.
    # Existing shortcuts/data stay untouched until the user CHOOSES
    # to perform the one-time debug-to-release signing migration.
    echo '! Companion app has an older or different signing certificate'
    echo '! Existing app and home-screen shortcut preserved; no uninstall performed'
    echo '! One-time migration: uninstall ONLY the old companion app through Android Settings, then reboot to install the release-signed companion'
    exit 17
    ;;
esac

echo "! Companion installation failed: $result"
exit 1
