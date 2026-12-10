#!/usr/bin/env bash
set -euo pipefail
umask 077

: "${WORLD_OF_WAR_ANDROID_SDK:?Set the Android SDK location.}"
: "${GITHUB_RUN_NUMBER:?Set the code update number.}"
: "${ANDROID_KEYSTORE_BASE64:?Configure the long-lived release keystore.}"
: "${ANDROID_KEYSTORE_PASSWORD:?Configure the release keystore password.}"
: "${ANDROID_KEY_ALIAS:?Configure the release alias.}"
: "${ANDROID_KEY_PASSWORD:?Configure the release key password.}"
: "${ANDROID_CERT_SHA256:?Pin the release certificate SHA-256.}"
[[ "$GITHUB_RUN_NUMBER" =~ ^[0-9]+$ && "$ANDROID_CERT_SHA256" =~ ^[a-fA-F0-9]{64}$ ]]
output="${1:?Pass an APK output directory}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir -p "$output"
printf %s "$ANDROID_KEYSTORE_BASE64" | base64 --decode > "$work/world-of-war.keystore"

python3 - "$GITHUB_RUN_NUMBER" <<'PY'
from pathlib import Path
import re
import sys

p = Path("export_presets.cfg")
run_id = int(sys.argv[1])
s = p.read_text()
s = re.sub(r"^version/code=.*$", f"version/code={110000+run_id}", s, flags=re.M)
s = re.sub(r"^version/name=.*$", f'version/name="1.1.{run_id}"', s, flags=re.M)
s, changes = re.subn(r"^package/signed=true$", "package/signed=false", s, flags=re.M)
assert changes == 1
p.write_text(s)
PY
"${GODOT_EXECUTABLE:-godot}" --headless --export-release Android "$work/unsigned.apk"
signer="$WORLD_OF_WAR_ANDROID_SDK/build-tools/36.1.0/apksigner"
"$signer" sign --ks "$work/world-of-war.keystore" --ks-key-alias "$ANDROID_KEY_ALIAS" \
  --ks-pass env:ANDROID_KEYSTORE_PASSWORD --key-pass env:ANDROID_KEY_PASSWORD \
  --v4-signing-enabled false --out "$work/signed.apk" "$work/unsigned.apk"
verify="$("$signer" verify --print-certs "$work/signed.apk")"
actual="$(awk -F ': ' '/Signer #1 certificate SHA-256 digest:/ {print $2}' <<< "$verify")"
if [[ "${actual,,}" != "${ANDROID_CERT_SHA256,,}" ]]; then
  printf 'APK signing certificate does not match the pinned Android certificate.\n' >&2
  exit 1
fi
mv "$work/signed.apk" "$output/World-of-War-RTS.apk"
