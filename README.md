
# Smart Wi-Fi Roaming

One KernelSU/Magisk ZIP with a privileged Wi-Fi roaming service, rootless Android companion APK, and bundled Wi-Fi connection helper.

## Installation

1. Open **Build Combined Module and Rootless APK** in GitHub Actions.
2. Download `Smart-WiFi-Roaming-Install-ZIP` and extract the inner `Smart-WiFi-Roaming.zip`.
3. Install that ZIP using KernelSU or Magisk and reboot.
4. Open the companion app. It does not need root permission.


## Trial 25: Trusted Wi-Fi wireless ADB / scrcpy

The companion has a separate **Wireless ADB / scrcpy** section, disabled by default. No app root permission or extra periodic Wi-Fi queries are required.
1. Pair your PC using Android's normal Wireless debugging pairing and select **Always allow on this network**.
2. In Smart Wi-Fi Roaming, select **Refresh current Wi-Fi** if needed, then **Select trusted Wi-Fi access points**. Tick the connected AP and save. Connect to other private APs and repeat to add them. Untick an AP to remove it.
3. Enable **Manage wireless debugging on trusted Wi-Fi**. The module uses native encrypted ADB only; it never edits authorization keys, enables port 5555, or unlocks Android.

The module attempts to restore ADB on a selected BSSID at boot and when Android broadcasts a Wi-Fi connection/state change; it turns ADB off on unselected or disconnected networks. Network approval and Windows pairing must still be performed normally. The root event listener is separate from roaming, charging pause and the calendar. No Wi-Fi scan or periodic ADB status query has been added. Selections are saved under /data/adb/wifi_smart_roam.adb. The UI shows the current AP and requested policy, not a verified PC connection. Disabling automation turns off wireless debugging once if it was managed. An unknown AP or unavailable BSSID is not trusted.

The receiver uses Android's system context in the rooted helper; verify device-specific behavior after installation, including unlocked, locked, after reboot, approved-network return, and charging-pause states. If the listener fails to register, check the log; the manual Refresh action still applies policy. First unlock after restart, Android trust prompts, mDNS/network isolation and OEM restrictions remain possible. Do not use public networks.

## Trial 24: Boot-time auto-reconnect works while charging

With **Pause while charging** enabled, the root module now allows the **initial automatic Wi-Fi reconnection on boot**, even when the charger is connected. Once any saved Wi-Fi connects (including an Android-native connection), it restores the normal charging pause, so no ordinary roaming or repeated network switching occurs while charging.

- This exception only applies to a root daemon started during early boot, with **Auto reconnect enabled** and Wi-Fi switched ON.
- It remains available for up to five minutes from the initial daemon start to handle Wi-Fi services that come online late. It ends immediately after Wi-Fi connects.
- It does **not** turn Wi-Fi ON when you or a calendar schedule switched it OFF. A scheduled Wi-Fi OFF window continues taking precedence.
- Restarting the module long after boot does not recreate the boot exception. Manual one-time checks still respect charging pause.
- Your 90% RSSI threshold, configured scan interval, charging toggle, calendar, rootless app, and permanent GitHub signing identity are unchanged.

Check the log for `BOOT: charger exemption active for first auto-reconnect only` and `BOOT: Wi-Fi connected; normal charging pause restored` (or the expiration message). The grace period is measured using device uptime, not wall-clock time.

## Trial 23: Durable cloud-only APK signing and recovery

Trial 23 keeps the permanent Android signing identity in GitHub Actions **encrypted repository secrets**. It no longer creates a different debug key on each build and never silently uninstalls the companion app.

**One-time setup:**

1. Create/open your Codespace on the repository's `main` branch (GitHub website → **Code → Codespaces**).
2. Run `bash scripts/setup-cloud-signing.sh` in its browser terminal. The script authenticates with your GitHub account when needed. You must authorize that access.
3. The script generates the permanent signing key **in GitHub's cloud**, stores the private key and password in encrypted GitHub Actions Secrets, and saves its public SHA-256 certificate fingerprint in GitHub Actions variable `APK_CERT_SHA256`. **By default, no backup file is created and no recovery passphrase is requested.**
4. If you specifically want an encrypted recovery backup, use `bash scripts/setup-cloud-signing.sh --backup` during first setup instead. Saving a backup is optional.
5. Rerun the build in GitHub Actions. The workflow verifies the keystore's public certificate fingerprint **and the final signed APK certificate fingerprint**. Mismatches fail without publishing an installation ZIP.

**Idempotent setup:** if all three GitHub entries already exist, rerunning the setup does not generate or rotate the signing key. If setup is partially completed, it refuses to make a new identity; restore the original key from your encrypted backup:

```bash
bash scripts/setup-cloud-signing.sh --restore /path/to/your-backup.enc
```

**Risk of no backup:** both the Android keystore and its password are needed to produce compatible upgrades. GitHub Secrets cannot be read back after saving them. Without a recovery copy, deleting or losing them means the original signing identity cannot be recovered, requiring a new certificate and another app reinstall. No private key is checked into this repository, and neither key generation nor signing happens on your phone or PC.

**One-time Android migration:** older debug-signed companion apps cannot be updated with a different signing identity. After the new release-signed ZIP is built, you may need to manually uninstall **only the companion APK** once (Android Settings), then reboot. Its existing launcher shortcut may disappear for that final migration; all subsequent in-place updates preserve it. The KernelSU module configuration is unaffected.

## Trial 22: Manual override and ON confirmation

The Wi-Fi calendar now honors a manual Wi-Fi ON even when the scheduled OFF window began with Wi-Fi already switched off. It records this as an override until the next occurrence, rather than continuing to block roaming.

When the scheduled OFF window ends, the module verifies Wi-Fi actually became enabled before clearing its ownership marker. If Android has not enabled Wi-Fi yet, it retries at the next check rather than silently losing the pending restore. It never restores Wi-Fi that was already manually off at the beginning of a window.

## Trial 21: Wi-Fi calendar OFF/ON scheduling

The root module now supports two kinds of Wi-Fi schedule through the companion app:

- **Calendar date:** select one exact date, OFF time and ON time.
- **Every week:** choose any combination of Monday through Sunday, plus OFF and ON times. Each selected day is when its OFF window **starts**.
- The ON time can be earlier than the OFF time; for example, **Monday 23:00 → Tuesday 07:00**.
- **Schedule disabled by default.** No Wi-Fi toggling occurs until enabled and saved in the app.
- The module uses your **phone's local time**, and checks the schedule during its existing roaming daemon loop. It needs no background companion process or Android calendar permission.
- At the start of a window, if Wi-Fi is ON the root module turns it OFF with `cmd wifi set-wifi-enabled disabled`. At the end it turns Wi-Fi ON **only if the module previously turned it off**. If Wi-Fi was manually OFF beforehand, it remains OFF.
- If you manually turn Wi-Fi ON while a scheduled window is active, this overrides the OFF window until the next occurrence.
- Disabling or editing an active schedule releases its OFF state. Charging-pause only affects roaming scans, **not** explicit Wi-Fi calendar events.
- The schedule is stored in `/data/adb/wifi_smart_roam.conf`, survives upgrades and reboot, and is checked even when the companion app is closed. The ownership marker is `/data/adb/wifi_smart_roam.schedule.state`.

**Note:** Schedule transitions are approximate, occurring at the next daemon check (normally within the set check interval; while Wi-Fi is scheduled OFF, within approximately 30 seconds). Transitions while the phone is powered off or root/module service unavailable cannot execute; the daemon reconciles the schedule when it next runs. An inactive root module cannot turn Wi-Fi back ON.

Wi-Fi toggle syntax is supported by Android 13's Wi-Fi shell service. Trial 17 file-lock handling and Trial 18 adaptive scanning are unchanged.

## Trial 20: GitHub cloud-only permanent signing

**No local signing on Android or a PC.** Generate the permanent Android release-signing key **once in GitHub Codespaces**, store the private key and password as encrypted **GitHub Actions repository secrets**, and sign all later builds automatically on **GitHub-hosted Actions runners**.

### One-time cloud setup

1. In the GitHub repository, select **Code → Codespaces → Create codespace on main**. This opens a Linux development environment in your web browser.
2. In the Codespace terminal, run `bash scripts/setup-cloud-signing.sh`. The script generates a new private PKCS#12 signing keystore in the cloud, uploads it directly to Actions secrets, saves the public certificate fingerprint as repository Actions variable `APK_CERT_SHA256`, then deletes its temporary keystore.
3. The script handles GitHub CLI authentication in the Codespace. Approve access as the repository owner when prompted. Do **not** paste any tokens or private keys in a chat.
4. Go to **Actions → Build Combined Module and Rootless APK → Run workflow**, selecting `main`. The workflow refuses to build unless both secret values and the expected public fingerprint are configured.
5. After the green build, install the ZIP in KernelSU. One *final* manual removal of an old debug-signed companion app may be necessary, because Android requires matching signatures. After that, the app updates in place and the home shortcut remains.

Do **not** run the key-generation script on your phone or computer. By default it keeps no separate recovery backup. GitHub's encrypted repository secrets cannot be read afterward; if the secrets are lost or deleted, seamless updates with the existing app certificate cannot be recovered. An optional encrypted backup is available with `--backup`.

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

GitHub Actions builds the companion APK and Wi-Fi helper into one installable module ZIP **only after permanent signing has been configured**. Debug-signing fallback is disabled to avoid breaking home-screen shortcuts.

Run `bash scripts/setup-cloud-signing.sh` once in GitHub Codespaces to create the release key and save it as GitHub Actions Secrets. The mandatory GitHub Actions secrets are `APK_KEYSTORE_BASE64` and `APK_KEYSTORE_PASSWORD`, with public fingerprint stored in Actions variable `APK_CERT_SHA256`. Key alias: `smart-wifi-roaming`.

Never store a private keystore in this repository. The default setup creates **no backup archive**. If GitHub loses its encrypted secrets, a new certificate will be needed, with an app reinstall. **No local signing is performed.**
