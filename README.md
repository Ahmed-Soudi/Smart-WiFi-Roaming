# Smart Wi-Fi Roaming

Combined Magisk / KernelSU Wi-Fi roaming module and Android companion app.

## Installation

1. Build the project using GitHub Actions.
2. Download the Smart-WiFi-Roaming-Install-ZIP artifact.
3. Extract Smart-WiFi-Roaming.zip from the artifact.
4. Install Smart-WiFi-Roaming.zip through KernelSU or Magisk.
5. Reboot.
6. Open Smart Wi-Fi Roaming from the Android launcher.

The companion app is installed silently by the module using
pm install -r --user 0.

There is no separate APK installation step.

## Configuration

Module ID: wifi_smart_roam
Android package: com.soudi.wifiroam
Configuration: /data/adb/wifi_smart_roam.conf
Log: /data/adb/wifi_smart_roam.log

Default scan interval: 30 seconds
Default signal threshold: 60%
Default cooldown: 60 seconds

The module Action button opens the companion app.

## Existing helper dependency

The Trial 1 module used a compiled WifiConnect helper that was
not included in its source ZIP.

The installer preserves it from the previously installed module
or the original test directory.

A fresh installation without that helper is not yet supported.

## APK signing

GitHub Actions builds a debug APK by default.

To preserve APK update compatibility, configure:

APK_KEYSTORE_BASE64
APK_KEYSTORE_PASSWORD

The PKCS12 keystore must use the alias smart-wifi-roaming,
with the same key password and store password.

Store the signing information in GitHub Actions secrets.
Never commit the private keystore to the public repository.

## Compatibility

Samsung Galaxy M12, SM-M127F, Android 13.

Other devices have not been tested.