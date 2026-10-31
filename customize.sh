#!/system/bin/sh

ui_print '- Smart Wi-Fi Roaming: installing module and companion app'

APK="$MODPATH/manager.apk"

[ -s "$APK" ] || abort '! manager.apk is missing from the installation ZIP'

# Preserve the tested Wi-Fi helper from Trial 1.
mkdir -p "$MODPATH/bin"

if [ ! -s "$MODPATH/bin/classes.dex" ]; then
  for source in \
    /data/adb/modules/wifi_smart_roam/bin/classes.dex \
    /data/local/tmp/wifi-roam-test/classes.dex; do

    if [ -s "$source" ]; then
      cp "$source" "$MODPATH/bin/classes.dex" || abort '! Failed to preserve Wi-Fi helper'
      break
    fi
  done
fi

[ -s "$MODPATH/bin/classes.dex" ] || abort '! Missing WifiConnect helper from Trial 1.'

CONF=/data/adb/wifi_smart_roam.conf

if [ ! -f "$CONF" ]; then
  umask 077
  cat > "$CONF" <<'CFG'
ENABLED=0
AUTO_RECONNECT=0
THRESHOLD=60
INTERVAL=30
COOLDOWN=60
MARGIN_DBM=10
CFG
  ui_print '- Created default config (roaming initially off)'
else
  ui_print '- Preserving existing roaming settings'
fi

chmod 600 "$CONF"

set_perm "$MODPATH/roam.sh" 0 0 0755
set_perm "$MODPATH/service.sh" 0 0 0755
set_perm "$MODPATH/action.sh" 0 0 0755
set_perm "$MODPATH/bin/classes.dex" 0 0 0644
set_perm "$APK" 0 0 0644

# Silent installation without launching Package Installer.
output=$(/system/bin/pm install -r --user 0 "$APK" 2>&1)

case "$output" in
  *Success*)
    rm -f "$MODPATH/.manager-install-pending"
    ui_print '- Companion APK installed silently for user 0'
    ;;
  *)
    touch "$MODPATH/.manager-install-pending"
    ui_print '! APK installation did not complete; retry after reboot'
    ui_print "! $output"
    ;;
esac

ui_print '- Installation complete. Reboot to start roaming service.'