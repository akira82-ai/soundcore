#!/bin/bash
# Assemble a signed macOS app in a fresh local build directory.
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ $# != 1 || ! "$1" =~ ^[1-9][0-9]*$ ]]; then
    echo "用法：Scripts/make-app.sh 递增构建号" >&2
    exit 1
fi
BUILD_NUMBER="$1"
VERSION="$(sed -n 's/^当前版本：`\([0-9.]*\)`$/\1/p' README.md)"
SIGN_IDENTITY="${SOUNDCORE_SIGN_IDENTITY:-Soundcore Local Signing}"
swift build -c release >&2
BIN="$(swift build -c release --show-bin-path)"
SPARKLE=".build/artifacts/soundcore/Sparkle"
OUT="$(mktemp -d "$PWD/.build/package-XXXXXX")"
APP="$OUT/Soundcore.app"
mkdir -p "$APP/Contents/"{MacOS,Frameworks,Resources}
cp "$BIN/Soundcore" "$APP/Contents/MacOS/"
ditto "$BIN/Soundcore_Soundcore.bundle" "$APP/Contents/Resources/Soundcore_Soundcore.bundle"
ditto "$SPARKLE/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"
cp NOTICE "$APP/Contents/Resources/NOTICE"
cp Sources/Soundcore/Resources/声笺.icns "$APP/Contents/Resources/"
cp "$SPARKLE/LICENSE" "$APP/Contents/Resources/Sparkle-LICENSE.txt"

python3 - "$APP/Contents/Info.plist" "$VERSION" "$BUILD_NUMBER" <<'PY'
import base64, os, plistlib, re, sys
from urllib.parse import urlsplit

path, version, build = sys.argv[1:]
if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", version):
    raise SystemExit("README 的产品版本号无效")
info = dict(CFBundleIdentifier="ai.akira82.soundcore", CFBundleName="Soundcore",
            CFBundleDisplayName="Soundcore", CFBundleExecutable="Soundcore",
            CFBundleIconFile="声笺.icns",
            CFBundlePackageType="APPL", CFBundleShortVersionString=version,
            CFBundleVersion=build, LSMinimumSystemVersion="15.0",
            NSBluetoothAlwaysUsageDescription="Soundcore 使用蓝牙连接录音豆并同步录音。")
feed = os.environ.get("SOUNDCORE_UPDATE_FEED", "")
key = os.environ.get("SOUNDCORE_UPDATE_PUBLIC_KEY", "")
if feed or key:
    url = urlsplit(feed)
    if url.scheme != "https" or not url.hostname or url.username is not None or url.fragment:
        raise SystemExit("需要无凭证、无片段的 HTTPS 更新源")
    if len(base64.b64decode(key, validate=True)) != 32:
        raise SystemExit("需要 Sparkle Ed25519 更新公钥")
    info.update(SUFeedURL=feed, SUPublicEDKey=key, SURequireSignedFeed=True,
                SUVerifyUpdateBeforeExtraction=True, SUSignedFeedFailureExpirationInterval=0,
                SUEnableAutomaticChecks=False, SUAllowsAutomaticUpdates=False)
with open(path, "wb") as output:
    plistlib.dump(info, output)
PY

FW="$APP/Contents/Frameworks/Sparkle.framework"
while IFS= read -r -d '' nested; do
    codesign --force --sign "$SIGN_IDENTITY" --options runtime --preserve-metadata=identifier,entitlements "$nested"
done < <(find "$FW/Versions/B" -depth \( -name '*.app' -o -name '*.xpc' -o -name Autoupdate \) -print0)
codesign --force --sign "$SIGN_IDENTITY" --options runtime "$FW"
codesign --force --sign "$SIGN_IDENTITY" --options runtime "$APP"
codesign --verify --deep --strict "$APP"
printf '%s\n' "$APP"
