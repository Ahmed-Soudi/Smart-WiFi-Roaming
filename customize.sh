
#!/system/bin/sh

ui_print '- Smart Wi-Fi Roaming Trial 25: trusted Wi-Fi wireless ADB automation'

APK="$MODPATH/manager.apk"
DEX="$MODPATH/bin/classes.dex"

# Every required component comes from this ZIP.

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

[ -s "$MODPATH/uninstall.sh" ] ||
  abort '! uninstall.sh is missing from this ZIP'

[ -s "$MODPATH/adb-policy.sh" ] || abort '! adb-policy.sh is missing from this ZIP'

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
PAUSE_WHILE_CHARGING=1
CFG

  ui_print '- Created default settings: roaming and reconnect ON'
else
  ui_print '- Preserved existing roaming settings'
fi

chmod 600 "$CONF"

set_perm "$MODPATH/roam.sh" 0 0 0755
set_perm "$MODPATH/bridge.sh" 0 0 0755
set_perm "$MODPATH/adb-policy.sh" 0 0 0755
set_perm "$MODPATH/install-app.sh" 0 0 0755
set_perm "$MODPATH/uninstall.sh" 0 0 0755
set_perm "$MODPATH/service.sh" 0 0 0755
set_perm "$MODPATH/action.sh" 0 0 0755
set_perm "$DEX" 0 0 0644
set_perm "$APK" 0 0 0644

ui_print '- Built-in WifiConnect helper found'
ui_print '- No previous trial is required'

if /system/bin/sh "$MODPATH/install-app.sh"; then
  rm -f "$MODPATH/.manager-install-pending"

  ui_print '- Companion installed silently without granting app root'
else
  install_status=$?
  touch "$MODPATH/.manager-install-pending"

  if [ "$install_status" = 17 ]; then
    ui_print '! Different APK signature: the old companion app has NOT been uninstalled'
    ui_print '! One-time migration: manually uninstall ONLY the companion app, then reboot'
    ui_print '! Existing settings, module and current home shortcut are untouched'
  else
    ui_print '! App installation will be retried after reboot'
  fi
fi

ui_print '- Wi-Fi daemon will start as soon as KernelSU starts its service'
ui_print '- Stale scan locks no longer block roaming after a crash or reboot'
ui_print '- Duplicate service starts are ignored'
ui_print '- Handles disable, module removal, and reroot/reinstall'
ui_print '- Permanent APK release signing; no automatic uninstall on mismatch'
ui_print '- Charging pause remains adjustable in the app'
ui_print '- Module installed. Reboot to activate Wi-Fi roaming.'
