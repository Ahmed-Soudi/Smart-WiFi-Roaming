
#!/system/bin/sh

MODDIR=${0%/*}
APK="$MODDIR/manager.apk"
PACKAGE=com.soudi.wifiroam

[ -s "$APK" ] || {
  echo '! Companion APK missing'
  exit 1
}

result=$(/system/bin/pm install -r --user 0 "$APK" 2>&1)

case "$result" in
  *Success*)
    echo '- Companion installed or updated silently'
    exit 0
    ;;

  *INSTALL_FAILED_UPDATE_INCOMPATIBLE*)
    # Old GitHub debug builds may have different signatures.
    # App-local preferences are reset. Module config is untouched.
    echo '- Old companion signature differs; reinstalling without a dialog'

    removed=$(/system/bin/pm uninstall --user 0 "$PACKAGE" 2>&1)

    case "$removed" in
      *Success*)
        result=$(/system/bin/pm install -r --user 0 "$APK" 2>&1)

        case "$result" in
          *Success*)
            echo '- Companion reinstalled silently'
            exit 0
            ;;
        esac
        ;;

      *)
        echo "! Could not uninstall old companion: $removed"
        exit 1
        ;;
    esac
    ;;
esac

echo "! Companion installation failed: $result"
exit 1
