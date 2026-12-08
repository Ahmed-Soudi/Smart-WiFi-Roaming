#!/usr/bin/env bash
# GitHub Codespaces ONLY: one-time, permanent Android APK signing setup.
# Usage:
#   bash scripts/setup-cloud-signing.sh
#   bash scripts/setup-cloud-signing.sh --restore /path/to/backup.enc
# Never commit a private signing key or store passwords in the repository.
set -euo pipefail
umask 077
export LC_ALL=C

repo="Ahmed-Soudi/Smart-WiFi-Roaming"
backup_dir="$HOME/smart-wifi-roaming-signing-backup"
restore_path=""

if [[ $# -ne 0 ]]; then
  [[ $# -eq 2 && "$1" == "--restore" ]] || {
    echo "Usage: bash scripts/setup-cloud-signing.sh [--restore /path/to/backup.enc]" >&2
    exit 2
  }
  restore_path="$2"
fi

[[ -n "${CODESPACE_NAME:-}" ]] || {
  echo "ERROR: This script must run in a GitHub Codespace, not on your device or PC." >&2
  exit 2
}
for tool in gh keytool openssl base64 tar; do
  command -v "$tool" >/dev/null 2>&1 || {
    echo "ERROR: Missing required tool: $tool" >&2
    exit 2
  }
done

# In Codespaces the default GITHUB_TOKEN often lacks permission to manage
# Actions secrets, and would override an owner's saved gh credentials.
unset GH_TOKEN GITHUB_TOKEN
if ! gh auth status >/dev/null 2>&1; then
  echo "Authenticate as the repository owner in this cloud Codespace."
  gh auth login --hostname github.com --web --scopes repo
fi

if ! secrets="$(gh secret list --repo "$repo" --app actions)" ||
   ! variables="$(gh variable list --repo "$repo")"; then
  echo "ERROR: GitHub login cannot manage this repository's Actions secrets." >&2
  echo "Run: gh auth refresh --hostname github.com --scopes repo" >&2
  echo "Then rerun the same setup command." >&2
  exit 3
fi

has_secret() {
  printf '%s\n' "$secrets" |
    awk -v key="$1" '$1 == key { found=1 } END { exit !found }'
}
has_variable() {
  printf '%s\n' "$variables" |
    awk -v key="$1" '$1 == key { found=1 } END { exit !found }'
}

present=0
has_secret APK_KEYSTORE_BASE64 && present=$((present + 1))
has_secret APK_KEYSTORE_PASSWORD && present=$((present + 1))
has_variable APK_CERT_SHA256 && present=$((present + 1))

if [[ -z "$restore_path" ]]; then
  if [[ "$present" -eq 3 ]]; then
    echo "Signing is already configured. No new key was generated."
    echo "Run the GitHub Actions build to validate the existing signing certificate."
    exit 0
  fi
  if [[ "$present" -ne 0 ]]; then
    echo "ERROR: Signing setup is incomplete ($present of 3 entries found)." >&2
    echo "Do NOT generate a different key. Restore from your encrypted backup:" >&2
    echo "bash scripts/setup-cloud-signing.sh --restore /path/to/backup.enc" >&2
    exit 4
  fi
fi

tmpdir="$(mktemp -d)"
trap 'rm -rf -- "$tmpdir"' EXIT
store="$tmpdir/keystore.p12"
passfile="$tmpdir/password.txt"
fingerprint_file="$tmpdir/fingerprint.txt"

read_backup_password() {
  [[ -t 0 ]] || {
    echo "ERROR: Open the Codespace's interactive terminal." >&2
    exit 5
  }
  read -r -s -p "Encrypted recovery-backup passphrase (at least 16 characters): " backup_pass
  printf '\n'
  [[ "${#backup_pass}" -ge 16 ]] || {
    echo "ERROR: Backup passphrase is too short." >&2
    exit 5
  }
  if [[ -z "$restore_path" ]]; then
    read -r -s -p "Repeat your recovery passphrase: " repeat_pass
    printf '\n'
    [[ "$backup_pass" == "$repeat_pass" ]] || {
      echo "ERROR: Backup passphrases differ." >&2
      exit 5
    }
    unset repeat_pass
  fi
}

# Backup is encrypted BEFORE the private key is installed as secrets.
# GitHub Actions secrets are intentionally unreadable after creation.
read_backup_password
export ROAM_RECOVERY_PASSWORD="$backup_pass"
unset backup_pass

if [[ -n "$restore_path" ]]; then
  [[ -r "$restore_path" ]] || {
    echo "ERROR: Encrypted backup not found: $restore_path" >&2
    exit 6
  }
  openssl enc -d -aes-256-cbc -pbkdf2 -iter 310000 \
    -pass env:ROAM_RECOVERY_PASSWORD -in "$restore_path" |
    tar -x -C "$tmpdir" keystore.p12 password.txt fingerprint.txt
else
  password="$(openssl rand -hex 24)"
  printf '%s' "$password" > "$passfile"
  keytool -genkeypair -noprompt \
    -alias smart-wifi-roaming -keyalg RSA -keysize 3072 \
    -validity 10000 -storetype PKCS12 \
    -keystore "$store" -storepass "$password" -keypass "$password" \
    -dname 'CN=Smart Wi-Fi Roaming, OU=Android, O=Soudi, C=EG' \
    >/dev/null 2>&1
fi

password="$(cat "$passfile")"
fingerprint="$(keytool -list -v -storetype PKCS12 \
  -keystore "$store" -storepass "$password" \
  -alias smart-wifi-roaming |
  sed -n 's/^[[:space:]]*SHA256: //p' | head -n 1)"

[[ "$fingerprint" =~ ^([0-9A-F]{2}:){31}[0-9A-F]{2}$ ]] || {
  echo "ERROR: Could not verify signing certificate." >&2
  exit 7
}

if [[ -n "$restore_path" ]]; then
  [[ "$(cat "$fingerprint_file")" == "$fingerprint" ]] || {
    echo "ERROR: Encrypted backup fingerprint does not match its keystore." >&2
    exit 7
  }
else
  printf '%s\n' "$fingerprint" > "$fingerprint_file"
  mkdir -p "$backup_dir"
  chmod 700 "$backup_dir"
  backup_path="$backup_dir/smart-wifi-roaming-${fingerprint//:/}.enc"

  tar -C "$tmpdir" -cf - keystore.p12 password.txt fingerprint.txt |
    openssl enc -aes-256-cbc -salt -pbkdf2 -iter 310000 \
      -pass env:ROAM_RECOVERY_PASSWORD -out "$backup_path"
  chmod 600 "$backup_path"
  # Verify recovery archive *before* copying keys into GitHub Secrets.
  openssl enc -d -aes-256-cbc -pbkdf2 -iter 310000 \
    -pass env:ROAM_RECOVERY_PASSWORD -in "$backup_path" |
    tar -tf - >/dev/null
fi
unset ROAM_RECOVERY_PASSWORD

existing_fingerprint="$(printf '%s\n' "$variables" |
  awk '$1 == "APK_CERT_SHA256" { print $2; exit }')"
if [[ -n "$existing_fingerprint" &&
      "$existing_fingerprint" != "$fingerprint" ]]; then
  echo "ERROR: Existing certificate fingerprint differs from your backup." >&2
  echo "Refusing to rotate signing keys." >&2
  exit 8
fi

# GitHub CLI encrypts Actions secrets before uploading them.
# Never expose the keystore/password through process arguments or logs.
base64 -w0 "$store" | gh secret set APK_KEYSTORE_BASE64 --repo "$repo" --app actions
printf '%s' "$password" |
  gh secret set APK_KEYSTORE_PASSWORD --repo "$repo" --app actions
gh variable set APK_CERT_SHA256 --repo "$repo" --body "$fingerprint"
unset password

# Make sure all three entries are present. Actual key match is also checked
# in the GitHub Actions build before and after the APK is signed.
secrets="$(gh secret list --repo "$repo" --app actions)"
variables="$(gh variable list --repo "$repo")"
has_secret APK_KEYSTORE_BASE64 &&
  has_secret APK_KEYSTORE_PASSWORD &&
  has_variable APK_CERT_SHA256 || {
    echo "ERROR: Incomplete GitHub Secrets upload. Restore from your backup." >&2
    exit 9
  }

echo "SUCCESS: Permanent Android signing identity installed in GitHub."
echo "Public APK certificate SHA-256: $fingerprint"
if [[ -z "$restore_path" ]]; then
  echo "IMPORTANT: Download this ENCRYPTED backup from your Codespace:"
  echo "$backup_path"
  echo "Store it securely outside Codespaces and keep the separate passphrase."
  echo "Codespaces may be deleted, and Actions secrets cannot be exported."
else
  echo "Recovered the original signing identity from your encrypted backup."
fi
echo "Now rerun the GitHub Actions build. Do not generate another key."
