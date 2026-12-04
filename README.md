
# Smart Wi-Fi Roaming

One KernelSU/Magisk ZIP with a privileged Wi-Fi roaming service, rootless Android companion APK, and bundled Wi-Fi connection helper.

## Installation

1. Open **Build Combined Module and Rootless APK** in GitHub Actions.
2. Download `Smart-WiFi-Roaming-Install-ZIP` and extract the inner `Smart-WiFi-Roaming.zip`.
3. Install that ZIP using KernelSU or Magisk and reboot.
4. Open the companion app. It does not need root permission.


## Trial 13: Automatic charging pause

When external power is connected (USB, AC, or wireless), the module pauses its own scans, roaming, and auto-reconnect attempts. It **does not** turn Wi-Fi off or disconnect the current network.

Power status is detected through Android's battery service, with kernel battery status as a fallback. Charging pause stays active while plugged in, even at full battery. If status cannot be determined, the module retains normal operation.

The daemon remains active and checks charging state at the configured check interval. Once unplugged, it resumes automatically at the next check. If power is connected during a scan, a second check prevents that scan from initiating a connection; a third check runs immediately before a connection request. An already-running scan cannot be cancelled retroactively.

The app's roaming and reconnect toggles retain their saved values. Charging pause is automatic, without a separate app setting.

Existing configuration is preserved when upgrading, including the 90% threshold, 10-second interval, and disabled cooldown. If the phone boots while charging, module-initiated reconnection waits until it is unplugged.

Look for these log messages:
- `PAUSED: charger connected`
- `RESUMED: charger disconnected`

## Boot connection: Trial 12

The roaming daemon starts as soon as KernelSU executes `service.sh`.

It does not wait for `sys.boot_completed`, companion installation, or the previous 15-second delay.

The first check begins immediately, subject to Android's Wi-Fi services being available.

During the first two minutes after module startup:

- Wi-Fi enabled but disconnected: retry after 5 seconds.
- Android still booting and Wi-Fi unavailable: check readiness after 3 seconds.
- Wi-Fi already connected: use the normal check interval.

After the startup period, the configured check interval applies.

The module does not forcibly enable Wi-Fi if it has been switched off.

Android initialization, saved-network availability, and first-unlock requirements may still delay actual connections.

The companion bridge and fallback APK installation initialize independently after Android finishes booting.

## Default configuration

- Automatic roaming: ON (`ENABLED=1`)
- Auto reconnect: ON (`AUTO_RECONNECT=1`)
- Minimum candidate signal: 60% (`THRESHOLD=60`)
- Check interval: 30 seconds (`INTERVAL=30`)
- Cooldown after confirmed switch: 60 seconds (`COOLDOWN=60`)
- Minimum signal improvement: 10 dBm (`MARGIN_DBM=10`)

The app supports check intervals of 10–300 seconds and cooldowns of 0–300 seconds, both in 5-second increments.

Cooldown begins only after Android confirms connection to the target saved network.

Failed or unconfirmed attempts never create a new cooldown.

When the phone is disconnected, Auto reconnect ignores any previously recorded cooldown, including one from before a reboot.

The current configuration file is preserved during upgrades, including chosen thresholds and automatic-mode settings.

## On-device files

- Module: `/data/adb/modules/wifi_smart_roam/`
- Wi-Fi helper: `/data/adb/modules/wifi_smart_roam/bin/classes.dex`
- Configuration: `/data/adb/wifi_smart_roam.conf`
- Last confirmed connection timestamp: `/data/adb/wifi_smart_roam.last`
- Log: `/data/adb/wifi_smart_roam.log`
- Companion package: `com.soudi.wifiroam`

## Compatibility

Target: Samsung Galaxy M12 SM-M127F, Android 13.

Other Android versions and Wi-Fi Binder implementations have not been verified.

Successful connections depend on Android permitting the underlying Wi-Fi operation.

## Building and signing

GitHub Actions builds the companion APK and Wi-Fi helper into one installable module ZIP.

A PC signing key is unnecessary.

Optional persistent signing secrets are `APK_KEYSTORE_BASE64` and `APK_KEYSTORE_PASSWORD`, with key alias `smart-wifi-roaming`.
