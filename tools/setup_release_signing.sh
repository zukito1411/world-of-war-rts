#!/usr/bin/env bash
set -euo pipefail
umask 077

repo="zukito1411/world-of-war-rts"
make_key=false
if [[ ${1:-} == --create ]]; then
  make_key=true
  shift
fi
if [[ $# != 1 ]]; then
  printf 'Usage: bash tools/setup_release_signing.sh [--create] /path/to/world-of-war.p12\n' >&2
  exit 2
fi
key="$1"
gh auth status --hostname github.com >/dev/null
trap 'unset WOW_RELEASE_STORE_PASSWORD WOW_RELEASE_KEY_PASSWORD WOW_RELEASE_ALIAS' EXIT
existing="$(gh variable list --repo "$repo" --json name,value --jq '.[] | select(.name=="ANDROID_CERT_SHA256") | .value')"

if $make_key; then
  if [[ -e "$key" || -n "$existing" ]]; then
    printf 'Use the existing World of War key. This command will not replace an active signing certificate.\n' >&2
    exit 1
  fi
  read -r -s -p 'New keystore password: ' WOW_RELEASE_STORE_PASSWORD
  printf '\n'
  read -r -s -p 'Confirm new keystore password: ' pass_confirmation
  printf '\n'
  [[ "$WOW_RELEASE_STORE_PASSWORD" == "$pass_confirmation" && "${#WOW_RELEASE_STORE_PASSWORD}" -ge 12 ]]
  unset pass_confirmation
  mkdir -p "$(dirname "$key")"
  WOW_RELEASE_ALIAS="world-of-war"
  WOW_RELEASE_KEY_PASSWORD="$WOW_RELEASE_STORE_PASSWORD"
  export WOW_RELEASE_STORE_PASSWORD
  keytool -genkeypair -keystore "$key" -storetype PKCS12 -alias "$WOW_RELEASE_ALIAS" \
    -storepass:env WOW_RELEASE_STORE_PASSWORD -keyalg RSA -keysize 3072 -validity 10000 \
    -dname 'CN=World of War RTS' >/dev/null
else
  [[ -f "$key" ]]
  read -r -p 'Keystore alias: ' WOW_RELEASE_ALIAS
  read -r -s -p 'Keystore password: ' WOW_RELEASE_STORE_PASSWORD
  printf '\n'
  read -r -s -p 'Key password (Enter to use keystore password): ' WOW_RELEASE_KEY_PASSWORD
  printf '\n'
  WOW_RELEASE_KEY_PASSWORD="${WOW_RELEASE_KEY_PASSWORD:-$WOW_RELEASE_STORE_PASSWORD}"
  export WOW_RELEASE_STORE_PASSWORD
fi

fingerprint="$(keytool -exportcert -keystore "$key" -alias "$WOW_RELEASE_ALIAS" -storepass:env WOW_RELEASE_STORE_PASSWORD | sha256sum)"
fingerprint="${fingerprint%% *}"
[[ "$fingerprint" =~ ^[[:xdigit:]]{64}$ ]]
if [[ -n "$existing" && "${existing,,}" != "$fingerprint" ]]; then
  printf 'This keystore has a different certificate from the World of War release key.\n' >&2
  exit 1
fi

base64 -w0 < "$key" | gh secret set ANDROID_KEYSTORE_BASE64 --repo "$repo"
printf %s "$WOW_RELEASE_STORE_PASSWORD" | gh secret set ANDROID_KEYSTORE_PASSWORD --repo "$repo"
printf %s "$WOW_RELEASE_ALIAS" | gh secret set ANDROID_KEY_ALIAS --repo "$repo"
printf %s "$WOW_RELEASE_KEY_PASSWORD" | gh secret set ANDROID_KEY_PASSWORD --repo "$repo"
gh variable set ANDROID_CERT_SHA256 --body "$fingerprint" --repo "$repo"
gh workflow run android.yml --repo "$repo" --ref main
