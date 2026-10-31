
#!/system/bin/sh

ui_print '- Smart Wi-Fi Roaming Trial 9: clean-install package'

APK="$MODPATH/manager.apk"
DEX="$MODPATH/bin/classes.dex"

# Every required component must come from THIS ZIP.
# Do not use files from any previous trial.

[ -s "$APK" ] ||
  abort '! manager.apk is missing from this ZIP'

[ -s "$DEX" ] ||
  abort '! bin/classes.dex is missing from this ZIP'

[ -s "$MODPATH/roam.sh" ] ||
  abort '! roam.sh is missing from this ZIP'

[ -s "$MODPATH/bridge.sh" ] ||
  abort '! bridge.sh is missing from this ZIP'

[ -s "$MODPATH/install-app.sh" ] ||
  abort '! install-app.sh is missing from this ZIP'

CONF=/data/adb/wifi_smart_roam.conf

if [ ! -f "$CONF" ]; then
  umask 077

  cat > "$CONF" <<'CFG'
ENABLED=1
AUTO_RECONNECT=1
THRESHOLD=60
INTERVAL=30
COOLDOWN=60
MARGIN_DBM=10
CFG

  ui_print '- Created default settings: both automatic modes ON'
else
  ui_print '- Preserved existing roaming settings'
fi

chmod 600 "$CONF"

set_perm "$MODPATH/roam.sh" 0 0 0755
set_perm "$MODPATH/bridge.sh" 0 0 0755
set_perm "$MODPATH/install-app.sh" 0 0 0755
set_perm "$MODPATH/service.sh" 0 0 0755
set_perm "$MODPATH/action.sh" 0 0 0755
set_perm "$DEX" 0 0 0644
set_perm "$APK" 0 0 0644

ui_print '- Built-in WifiConnect helper found'
ui_print '- No previous trial is required'

# Silent APK installation.
if /system/bin/sh "$MODPATH/install-app.sh"; then
  rm -f "$MODPATH/.manager-install-pending"
  ui_print '- Companion installed silently without granting app root'
else
  touch "$MODPATH/.manager-install-pending"
  ui_print '! App installation will be retried after reboot'
fi

ui_print '- Module installed. Reboot to activate Wi-Fi roaming.'
