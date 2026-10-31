
#!/system/bin/sh

ui_print '- Smart Wi-Fi Roaming: module + rootless companion app'

APK="$MODPATH/manager.apk"
[ -s "$APK" ] || abort '! manager.apk missing from the installation ZIP'

mkdir -p "$MODPATH/bin"

if [ ! -s "$MODPATH/bin/classes.dex" ]; then
  for source in \
    /data/adb/modules/wifi_smart_roam/bin/classes.dex \
    /data/local/tmp/wifi-roam-test/classes.dex; do

    if [ -s "$source" ]; then
      cp "$source" "$MODPATH/bin/classes.dex" ||
        abort '! Failed to preserve Wi-Fi helper'
      break
    fi
  done
fi

[ -s "$MODPATH/bin/classes.dex" ] ||
  abort '! WifiConnect helper missing from Trial 1'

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

  ui_print '- Created default config'
else
  ui_print '- Preserved existing roaming settings'
fi

chmod 600 "$CONF"

set_perm "$MODPATH/roam.sh" 0 0 0755
set_perm "$MODPATH/bridge.sh" 0 0 0755
set_perm "$MODPATH/install-app.sh" 0 0 0755
set_perm "$MODPATH/service.sh" 0 0 0755
set_perm "$MODPATH/action.sh" 0 0 0755
set_perm "$MODPATH/bin/classes.dex" 0 0 0644
set_perm "$APK" 0 0 0644

if /system/bin/sh "$MODPATH/install-app.sh"; then
  rm -f "$MODPATH/.manager-install-pending"
  ui_print '- Companion is installed without root permissions'
else
  touch "$MODPATH/.manager-install-pending"
  ui_print '! Companion install postponed; service will retry after reboot'
fi

ui_print '- Reboot to activate the root module bridge.'
