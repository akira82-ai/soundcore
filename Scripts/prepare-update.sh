#!/usr/bin/env bash
# Prepare a signed stable update locally. This script never uploads or publishes.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ $# != 3 ]]; then
    echo 'Usage: Scripts/prepare-update.sh /path/Soundcore.app https://github.com/OWNER/REPO/releases/download/TAG/ /path/release-notes.txt' >&2
    exit 1
fi
APP="$1"
PREFIX="$2"
NOTES="$3"
[[ -d "$APP" && -f "$NOTES" ]] || { echo 'App or release notes missing' >&2; exit 1; }
ARCHS="$(lipo -archs "$APP/Contents/MacOS/Soundcore")"
case "$ARCHS" in
    arm64|x86_64|'arm64 x86_64'|'x86_64 arm64') ;;
    *) echo "Unsupported architectures: $ARCHS" >&2; exit 1 ;;
esac
codesign --verify --deep --strict "$APP"
python3 - "$APP/Contents/Info.plist" "$PREFIX" <<'PY'
import base64, plistlib, sys, urllib.parse
with open(sys.argv[1], 'rb') as f: info = plistlib.load(f)
for value in [info.get('SUFeedURL', ''), sys.argv[2]]:
    url = urllib.parse.urlparse(value)
    if url.scheme != 'https' or not url.hostname or url.username or url.password or url.fragment:
        raise SystemExit('HTTPS feed and download URLs without credentials required')
if not sys.argv[2].endswith('/'): raise SystemExit('Download URL prefix must end in /')
try:
    if len(base64.b64decode(info.get('SUPublicEDKey', ''), validate=True)) != 32: raise ValueError()
except ValueError: raise SystemExit('A valid update public key is required')
if not info.get('SURequireSignedFeed') or not info.get('SUVerifyUpdateBeforeExtraction') or info.get('SUSignedFeedFailureExpirationInterval') != 0:
    raise SystemExit('Signed feeds and verification before extraction are required')
if info.get("CFBundleIdentifier") != "ai.akira82.soundcore": raise SystemExit("Expected a Soundcore bundle")
if not str(info['CFBundleVersion']).isdigit(): raise SystemExit('Build must be a monotonically increasing integer')
if info.get('SUAutomaticallyUpdate') or info.get('SUAllowsAutomaticUpdates'):
    raise SystemExit('Automatic installation is outside the first-release scope')
PY
BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$APP/Contents/Info.plist")"
GENERATOR="$(find .build/artifacts -path '*/Sparkle/bin/generate_appcast' -type f -print -quit)"
[[ -n "$GENERATOR" ]] || { echo 'Run swift build to resolve Sparkle tools first' >&2; exit 1; }
PUBLIC_KEY="$(/usr/libexec/PlistBuddy -c 'Print :SUPublicEDKey' "$APP/Contents/Info.plist")"
KEYCHAIN_PUBLIC_KEY="$("$(dirname "$GENERATOR")/generate_keys" --account "${SOUNDCORE_UPDATE_KEY_ACCOUNT:-ai.akira82.soundcore.sparkle}" -p)"
[[ "$PUBLIC_KEY" == "$KEYCHAIN_PUBLIC_KEY" ]] || { echo 'Signing account does not match the app public key' >&2; exit 1; }
OUT="$(mktemp -d "$PWD/.build/update-$BUILD.XXXXXX")"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$OUT/Soundcore-$BUILD.zip"
cp "$NOTES" "$OUT/Soundcore-$BUILD.txt"
# The signing key is read directly from Keychain, never passed as a command argument.
"$GENERATOR" --account "${SOUNDCORE_UPDATE_KEY_ACCOUNT:-ai.akira82.soundcore.sparkle}" --maximum-deltas 0 \
    --embed-release-notes --download-url-prefix "$PREFIX" \
    --link 'https://github.com/akira82-ai/soundcore' "$OUT"
"$(dirname "$GENERATOR")/sign_update" --account "${SOUNDCORE_UPDATE_KEY_ACCOUNT:-ai.akira82.soundcore.sparkle}" --verify "$OUT/appcast.xml"
swift Scripts/verify-update.swift "$APP/Contents/Info.plist" "$OUT/appcast.xml" "$OUT/Soundcore-$BUILD.zip" "$PREFIX"
(cd "$OUT" && shasum -a 256 "Soundcore-$BUILD.zip" appcast.xml > SHA256SUMS.txt)
echo "Prepared $OUT. Upload the immutable ZIP first; publish appcast.xml at SUFeedURL only after verifying its download."
echo 'Preserve older compatible appcast entries when combining releases. Never overwrite an already published ZIP.'
