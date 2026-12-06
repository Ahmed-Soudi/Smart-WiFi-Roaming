#!/usr/bin/env bash
# Run ONCE in GitHub Codespaces, not on a PC or Android phone.
# Signing material is generated in GitHub's cloud and stored as
# GitHub Actions repository secrets. It is never committed or logged.
set -euo pipefail
umask 077

repo="Ahmed-Soudi/Smart-WiFi-Roaming"

if [[ -z "${CODESPACE_NAME:-}" ]]; then
  echo "ERROR: Run this only inside GitHub Codespaces." >&2
  exit 2
fi

for tool in gh keytool openssl base64; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    echo "ERROR: Missing $tool in this Codespace." >&2
    exit 2
  fi
done

if ! gh auth status >/dev/null 2>&1 ||
   ! gh secret list -R "$repo" >/dev/null 2>&1; then
  echo "ERROR: GitHub CLI cannot manage repository Actions secrets." >&2
  echo "Your Codespace's default GITHUB_TOKEN may not have admin access." >&2
  echo "Authenticate as repository owner with GitHub CLI, then retry." >&2
  echo "In this Codespace: unset GH_TOKEN GITHUB_TOKEN" >&2
  echo "Then: gh auth login --web --scopes repo" >&2
  exit 3
fi

if gh secret list -R "$repo" |
   grep -Eq '^APK_KEYSTORE_(BASE64|PASSWORD)[[:space:]]'; then
  echo "ERROR: A release signing secret already exists." >&2
  echo "Refusing to overwrite a permanent signing identity." >&2
  echo "Review existing GitHub Actions secrets before continuing." >&2
  exit 4
fi

tmpdir="$(mktemp -d)"
trap 'rm -rf -- "$tmpdir"' EXIT
store="$tmpdir/smart-wifi-roaming.p12"
password="$(openssl rand -hex 24)"

# All key generation takes place in the ephemeral cloud Codespace.
keytool -genkeypair -noprompt \
  -alias smart-wifi-roaming -keyalg RSA -keysize 3072 \
  -validity 10000 -storetype PKCS12 \
  -keystore "$store" -storepass "$password" -keypass "$password" \
  -dname 'CN=Smart Wi-Fi Roaming, OU=Android, O=Soudi, C=EG' \
  >/dev/null 2>&1

fingerprint="$(keytool -list -v -storetype PKCS12 \
  -keystore "$store" -storepass "$password" \
  -alias smart-wifi-roaming |
  sed -n 's/^[[:space:]]*SHA256: //p' | head -n 1)"

if [[ ! "$fingerprint" =~ ^([0-9A-F]{2}:){31}[0-9A-F]{2}$ ]]; then
  echo "ERROR: Could not verify the generated certificate." >&2
  exit 5
fi

# GitHub CLI encrypts each Actions secret using GitHub's public key.
# Values are provided through stdin, never command-line args or logs.
base64 -w0 "$store" | gh secret set APK_KEYSTORE_BASE64 -R "$repo"
printf '%s' "$password" | gh secret set APK_KEYSTORE_PASSWORD -R "$repo"

# Public fingerprint, safe to store in a repository Actions variable.
gh variable set APK_CERT_SHA256 -R "$repo" -b "$fingerprint"
unset password

echo "SUCCESS: Permanent release signing configured in GitHub's cloud."
echo "Public certificate SHA-256: $fingerprint"
echo "The temporary .p12 is deleted automatically on exit."
echo "IMPORTANT: GitHub Secrets cannot be exported after saving."
echo "Keep a separate encrypted backup of your signing identity."
echo "Now open Actions and run 'Build Combined Module and Rootless APK'."
