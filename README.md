
# Smart Wi-Fi Roaming

One KernelSU/Magisk ZIP containing the root roaming service, rootless Android companion APK, and compiled WifiConnect helper.

No previous module, temporary helper, or separate APK installation is required.

## Install

1. Run the combined build in GitHub Actions.
2. Download the `Smart-WiFi-Roaming-Install-ZIP` artifact, then extract its inner `Smart-WiFi-Roaming.zip`.
3. Install that inner ZIP through KernelSU or Magisk, then reboot.
4. Open the companion app and adjust settings. The APK itself requires no root authorization.

## Defaults for a new configuration

- Automatic roaming: ON (`ENABLED=1`)
- Auto reconnect: ON (`AUTO_RECONNECT=1`)
- Minimum candidate signal: 60% (`THRESHOLD=60`)
- Delay between checks: 30 seconds (`INTERVAL=30`)
- **Cooldown after confirmed successful switch: 60 seconds (`COOLDOWN=60`)**
- Minimum candidate improvement: 10 dBm (`MARGIN_DBM=10`)

The app allows check intervals from 10 to 300 seconds in 5-second steps, and success-only cooldowns from **0 to 300 seconds**, also in 5-second steps. A cooldown of 0 disables the cooldown.

### Important: when a cooldown starts

A cooldown begins **only after Android reports that the target saved Wi-Fi network is connected**.

The module checks for up to approximately 16 seconds after requesting a connection.

If the switch fails or cannot be confirmed, the module **does not write a new cooldown timestamp**. It can retry at the next scheduled check.

A successful command invocation by itself is not considered a successful switch.

Scheduled checks during an active cooldown skip scanning. The check interval remains independent of the cooldown.

A 30-second interval does not guarantee exactly 30 seconds between scans because scans and connection attempts also take time.

The existing configuration `/data/adb/wifi_smart_roam.conf` is preserved during module updates. Fresh installs without that file receive the defaults above. In particular, existing 80% thresholds are preserved.

## On-device paths

- Root module: `/data/adb/modules/wifi_smart_roam/`
- Compiled Wi-Fi helper: `/data/adb/modules/wifi_smart_roam/bin/classes.dex`
- Configuration: `/data/adb/wifi_smart_roam.conf`
- Last **confirmed successful switch** timestamp: `/data/adb/wifi_smart_roam.last`
- Log: `/data/adb/wifi_smart_roam.log`
- Android package: `com.soudi.wifiroam`

The module uses dynamically detected saved Wi-Fi network IDs. It does not store Wi-Fi passwords.

Android's native auto-connection is separate from the module's Auto reconnect feature.

## Compatibility and signing

Target: Samsung Galaxy M12 SM-M127F on Android 13.

Other Android versions and OEMs have not been tested; the low-level Wi-Fi Binder interface can vary.

GitHub Actions builds the APK and helper and creates one combined installation ZIP.

Debug signing works without a PC signing key but may change across build runners.

For durable APK upgrades, configure `APK_KEYSTORE_BASE64` and `APK_KEYSTORE_PASSWORD` repository secrets for a PKCS12 certificate with alias `smart-wifi-roaming`.
