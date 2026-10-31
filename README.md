
# Smart Wi-Fi Roaming

One KernelSU/Magisk ZIP containing the roaming module, rootless Android companion APK, and compiled WifiConnect helper.

## Clean installation

1. Run the **Build Combined Module and Rootless APK** workflow in GitHub Actions.
2. Download the workflow's artifact and extract **Smart-WiFi-Roaming.zip**.
3. Install **Smart-WiFi-Roaming.zip** using KernelSU or Magisk. Do not install the APK separately.
4. Reboot and open the **Smart Wi-Fi Roaming** app.
5. Adjust the signal threshold and check interval as needed.

No previous trial, `/data/local/tmp` helper, Termux command, locally stored PC signing key, or APK root permission is required.

The ZIP contains `bin/classes.dex`, compiled from `wifi-helper/WifiConnect.java` by GitHub Actions. Installation fails clearly if the helper is missing.

The module starts a privileged roaming daemon and command bridge. The companion communicates over Android IPC and does not run `su`.

The installer silently installs the companion app using `pm install -r --user 0`. It retries after boot if Android's package manager is not ready during module installation.

## Defaults on a clean installation

- **Automatic roaming:** ON (`ENABLED=1`)
- **Auto reconnect:** ON (`AUTO_RECONNECT=1`)
- **Minimum candidate signal:** 60% (`THRESHOLD=60`)
- **Delay between checks:** 30 seconds (`INTERVAL=30`)
- **Switch cooldown:** 60 seconds (`COOLDOWN=60`)
- **Minimum signal improvement:** 10 dBm (`MARGIN_DBM=10`)

Both automatic modes start ON only when the module creates a **new configuration file**. On an upgrade, the installer preserves the entire existing configuration, including your chosen threshold (for example, 80%), interval, and on/off switches.

The delay is measured from the end of one check to the beginning of the next. It can be adjusted in the app from 10 to 300 seconds in 5-second increments and is persisted across reboots.

Android's built-in automatic Wi-Fi connection is independent of this module's Auto reconnect setting.

## Paths on device

- Module: `/data/adb/modules/wifi_smart_roam/`
- Compiled helper: `/data/adb/modules/wifi_smart_roam/bin/classes.dex`
- Config: `/data/adb/wifi_smart_roam.conf`
- Log: `/data/adb/wifi_smart_roam.log`
- App package: `com.soudi.wifiroam`

Saved Wi-Fi network IDs are detected dynamically. The module does not store or request saved Wi-Fi passwords.

The low-level Wi-Fi Binder interface may vary by Android version or OEM. The current target is Samsung Galaxy M12 (SM-M127F) Android 13. Other devices are not tested.

## Build and signing

GitHub Actions compiles the APK and the Wi-Fi helper, then packages a single installation ZIP.

A debug-signed APK needs no signing key on a PC. For stable APK updates across workflows, configure a persistent PKCS12 signing certificate through GitHub Actions secrets:

- `APK_KEYSTORE_BASE64`
- `APK_KEYSTORE_PASSWORD`

Use the key alias `smart-wifi-roaming`. A changed signing certificate can prevent an in-place APK update.
