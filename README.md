
# Smart Wi-Fi Roaming

One KernelSU/Magisk ZIP containing the roaming module, rootless Android companion APK, and a compiled WifiConnect helper.

## Clean installation

1. Run the **Build Combined Module and Rootless APK** workflow in GitHub Actions.
2. Download its artifact and extract **Smart-WiFi-Roaming.zip**.
3. Install that ZIP using KernelSU or Magisk. Do not install the APK separately.
4. Reboot and open the Smart Wi-Fi Roaming app.
5. Enable roaming and set the desired signal threshold in the app.

No previous trial, `/data/local/tmp` helper, Termux command, PC signing key, or APK root permission is required.

The ZIP contains `bin/classes.dex`, built from `wifi-helper/WifiConnect.java` in GitHub Actions. The installer fails clearly if the DEX is missing, instead of relying on an old copy.

The `wifi_smart_roam` module starts its own privileged roaming daemon and command bridge. The companion uses Android IPC to request settings changes and checks. The app does not run `su`.

The installer attempts `pm install -r --user 0` for the APK silently, with a fallback retry during boot if the package manager is not ready.

## Paths on device

- Module: `/data/adb/modules/wifi_smart_roam/`
- Compiled helper: `/data/adb/modules/wifi_smart_roam/bin/classes.dex`
- Config: `/data/adb/wifi_smart_roam.conf`
- Log: `/data/adb/wifi_smart_roam.log`
- Package name: `com.soudi.wifiroam`

Defaults: roaming off, auto reconnect off, minimum candidate signal 60%, 30-second scan interval, 60-second cooldown, 10 dBm improvement.

Saved Wi-Fi network IDs are detected dynamically; the module does not store or require Wi-Fi passwords.

The low-level Wi-Fi Binder interface can vary by Android version or OEM, so connection behavior still needs on-device verification.

Only Samsung Galaxy M12 SM-M127F Android 13 has been targeted.

## Build and signing

The GitHub Actions workflow builds the Android APK and helper, and packages one installable module ZIP.

No locally stored signing key is required.

A debug-signed APK can be used for a first installation. For update continuity, configure a persistent PKCS12 signing certificate through GitHub Actions secrets:

- `APK_KEYSTORE_BASE64`
- `APK_KEYSTORE_PASSWORD`

Use the alias `smart-wifi-roaming`.

A changed signing certificate can prevent an in-place Android APK update.
