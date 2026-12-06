
# Smart Wi-Fi Roaming

One KernelSU/Magisk ZIP with a privileged Wi-Fi roaming service, rootless Android companion APK, and bundled Wi-Fi connection helper.

## Installation

1. Open **Build Combined Module and Rootless APK** in GitHub Actions.
2. Download `Smart-WiFi-Roaming-Install-ZIP` and extract the inner `Smart-WiFi-Roaming.zip`.
3. Install that ZIP using KernelSU or Magisk and reboot.
4. Open the companion app. It does not need root permission.


## Trial 19: Stable APK signing and home-screen shortcuts

The companion app is now built **only** when GitHub Actions has the permanent, verified release-signing certificate. The previous fallback to a changing GitHub Actions debug signing key is disabled. The installer also **never silently uninstalls** an existing companion app on signature mismatch.

**Public expected release certificate SHA-256:** `1F:4A:8E:A0:9F:7F:2E:C2:6F:D7:FC:02:9E:31:22:75:26:D9:A0:EB:6C:34:FF:0D:5A:C0:1B:B2:83:ED:0F:1E`

### One-time setup (keep credentials private)

1. Download and safely back up the private signing bundle provided separately.
2. Open [this repository's Actions secrets](https://github.com/Ahmed-Soudi/Smart-WiFi-Roaming/settings/secrets/actions).
3. Add repository secret `APK_KEYSTORE_BASE64`: the full single-line Base64 certificate data in the private setup file.
4. Add repository secret `APK_KEYSTORE_PASSWORD`: the keystore password in the same setup file.
5. Manually run **Actions → Build Combined Module and Rootless APK → Run workflow** on `main`. Builds fail closed until *both* secrets are configured correctly and the signing certificate matches the pinned fingerprint.
6. Download the new `Smart-WiFi-Roaming-Install-ZIP` artifact after a green build.

**First migration from an old debug APK:** the old app cannot be updated in place because Android requires matching signing certificates. If installing the new ZIP reports a signature mismatch, uninstall **only the old Smart Wi-Fi Roaming companion app** in Android Settings and reboot with Trial 19 installed. The module retries companion installation after boot. You will need to add its home-screen shortcut **one final time**. Do not remove the KernelSU module or its persistent config.

**Every later signed update:** Android accepts `pm install -r` without uninstalling the app, so its launcher shortcut and local data are retained. If the key is accidentally changed, GitHub Actions refuses to build rather than silently rotating certificates. If you still install a mismatched APK manually, the module refuses to uninstall the current app automatically.

Never publish the `.p12`, Base64 keystore secret, or password. Keep your private backup: without the signing key, future seamless updates to this app's package cannot be produced.

## Trial 18: Adaptive RSSI-triggered scanning

The app's check interval (10 seconds in your current setup) now controls a **lightweight connected-Wi-Fi signal check** rather than an unconditional nearby-network scan.

- **Current signal at or above threshold:** no module-initiated full scan.
- **Current signal below threshold:** scan for stronger saved networks, retaining the existing 10 dBm margin requirement.
- **Signal remains weak:** normally wait at least 20 seconds between full scans, but scan sooner if the RSSI drops by another 5 dBm.
- **Disconnected with auto reconnect ON:** continue scanning as before so boot-time reconnect is not delayed.
- **Wi-Fi OFF or Pause while charging ON:** respect the existing behavior.
- **Run one check now:** bypass adaptive gating and scan immediately.
- **Current RSSI unavailable:** fall back to the previously working scan behavior rather than silently disabling switching.

Your existing percentage mapping is unchanged: 90% means -55 dBm. This number now serves both as the trigger for a full scan of alternatives and as the minimum accepted candidate signal. An already strong connection will not scan to search for a stronger access point.

This reduces **module-initiated active scans**; it does not eliminate all brief signal checks or Android's own background network management. Actual battery savings depend on coverage and device behavior.

## Trial 17: Fix Android mksh 'Bad file descriptor'

Trial 15 switched to crash-safe advisory locks, but the on-device **Android mksh** shell closed its nonstandard file descriptors before launching `toybox flock`. This caused the confirmed `flock: flock: Bad file descriptor` error on both automatic and manual checks, leaving roaming disabled even though the daemon was running.

Trial 17 passes the open descriptor explicitly on each external flock call:

- Scan lock: `/system/bin/toybox flock -n 9 9>&9`
- Service lock: `/system/bin/toybox flock -n 8 8>&8`

The extra `n>&n` redirection tells mksh to pass the existing descriptor to the external command instead of closing it on exec. The owning shell retains the open descriptor, so the kernel lock still guards the full scan or service lifetime. Both locks are released automatically after a process terminates, even if the device is unrooted or the module is removed.

The build now includes a regression test using **mksh** and the system `flock` command to check descriptor inheritance, contention, and acquisition after a lock-holder exits.

Existing defaults, configured settings, rootless companion app, optional charging pause, and Trial 16 removal/reroot handling remain unchanged.

## Trial 16: Module removal, unroot and reroot

The module now checks that its installed directory and `module.prop` still exist, and that neither KernelSU's `disable` nor `remove` marker is present. The roaming daemon and bridge stop when the module becomes disabled, queued for removal, or disappears. Additional checks prevent new scans/connections after removal during a check.

- **Module removed using KernelSU or Magisk:** `uninstall.sh` removes the obsolete empty lock directory when the manager executes the hook. The configuration, logs and last-connection timestamp remain available for future reinstall.
- **Unroot without proper uninstall:** the hook may not execute, but the kernel's scan and service locks release automatically when their processes end or the device reboots; no stale lock can block reinstall.
- **Reroot with the module still installed:** when the root manager retains and enables it, the boot service can start again. Depending on the root manager, you may need to reenable it.
- **Reroot after actually removing the module:** reinstall the module ZIP and reboot. Restoring root alone cannot resurrect a removed module.
- **Reinstall:** existing `/data/adb/wifi_smart_roam.conf` settings are reused. Legacy locks are ignored and cleaned up on startup, even when `uninstall.sh` never ran.
- The **rootless companion app** remains installed on removal, and reports the root service unavailable until the module is active again.

The implementation cannot make privileged roaming operate without a live root/module environment. An already-in-progress Wi-Fi connection request may finish after removal is marked; no new one is started thereafter.

## Trial 14: Optional charging pause

With **Pause while charging** ON (default), connecting USB, AC, wireless charging, or a power bank pauses the module's own scans, roaming, and auto-reconnect attempts. It **does not** turn Wi-Fi off or disconnect the current network.

Power status is detected through Android's battery service, with kernel battery status as a fallback. Charging pause stays active while plugged in, even at full battery. If status cannot be determined, the module retains normal operation.

The daemon remains active and checks charging state at the configured check interval. Once unplugged, it resumes automatically at the next check. If power is connected during a scan, a second check prevents that scan from initiating a connection; a third check runs immediately before a connection request. An already-running scan cannot be cancelled retroactively.

The companion app now has a **Pause while charging** toggle. Turn it OFF when using a power bank to continue roaming while plugged in. Turn it ON to pause roaming on external power. The setting persists across reboots. The toggle does not attempt to distinguish a power bank from a wall charger. Automatic roaming and auto reconnect retain their own independent preferences.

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
- Pause while charging: ON (`PAUSE_WHILE_CHARGING=1`)

The app supports check intervals of 10–300 seconds and cooldowns of 0–300 seconds, both in 5-second increments.

Cooldown begins only after Android confirms connection to the target saved network.

Failed or unconfirmed attempts never create a new cooldown.

When the phone is disconnected, Auto reconnect ignores any previously recorded cooldown, including one from before a reboot.

The current configuration file is preserved during upgrades, including chosen thresholds and automatic-mode settings. Older configurations that do not yet contain `PAUSE_WHILE_CHARGING` behave as if it were ON until changed in the app.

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
