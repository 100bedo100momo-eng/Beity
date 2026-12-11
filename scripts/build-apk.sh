#!/usr/bin/env bash
set -Eeuo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="${BUILD_DIR:-$ROOT/.apk-build}"
OUTPUT="${APK_OUTPUT:-$ROOT/artifacts/Baytna.apk}"
SDK_ROOT="${ANDROID_SDK_ROOT:-${ANDROID_HOME:-}}"

fail() {
  printf 'APK build failed: %s\n' "$*" >&2
  exit 1
}

[[ -n "$SDK_ROOT" && -d "$SDK_ROOT" ]] || fail 'ANDROID_SDK_ROOT or ANDROID_HOME is not set'
command -v java >/dev/null || fail 'java is required'
command -v javac >/dev/null || fail 'javac is required'
command -v zip >/dev/null || fail 'zip is required'
command -v unzip >/dev/null || fail 'unzip is required'
command -v keytool >/dev/null || fail 'keytool is required'

latest_sdk_dir() {
  find "$1" -mindepth 1 -maxdepth 1 -type d -name "$2" -print 2>/dev/null | sort -V | tail -n 1
}

PLATFORM_DIR="$(latest_sdk_dir "$SDK_ROOT/platforms" 'android-*')"
BUILD_TOOLS_DIR="$(latest_sdk_dir "$SDK_ROOT/build-tools" '*')"
[[ -n "$PLATFORM_DIR" && -f "$PLATFORM_DIR/android.jar" ]] || fail 'no Android platform android.jar found'
[[ -n "$BUILD_TOOLS_DIR" ]] || fail 'no Android build-tools directory found'

AAPT2="$BUILD_TOOLS_DIR/aapt2"
D8="$BUILD_TOOLS_DIR/d8"
APKSIGNER="$BUILD_TOOLS_DIR/apksigner"
ZIPALIGN="$BUILD_TOOLS_DIR/zipalign"
for tool in "$AAPT2" "$D8" "$APKSIGNER" "$ZIPALIGN"; do
  [[ -x "$tool" ]] || fail "missing executable: $tool"
done

rm -rf "$BUILD_DIR"
mkdir -p \
  "$BUILD_DIR/src/com/baytna" \
  "$BUILD_DIR/classes" \
  "$BUILD_DIR/dex" \
  "$BUILD_DIR/res/drawable" \
  "$BUILD_DIR/assets"
mkdir -p "$(dirname "$OUTPUT")"
rm -f "$OUTPUT" "$OUTPUT.idsig"

printf 'Building relative-path PWA bundle...\n'
(cd "$ROOT" && npm run build -- --base=./)
cp -a "$ROOT/dist/." "$BUILD_DIR/assets/"

cp "$ROOT/android/MainActivity.java" "$BUILD_DIR/src/com/baytna/MainActivity.java"
cp "$ROOT/android/AndroidManifest.xml" "$BUILD_DIR/AndroidManifest.xml"
cp "$ROOT/public/icon-192.png" "$BUILD_DIR/res/drawable/icon.png"

printf 'Linking Android resources...\n'
"$AAPT2" compile --dir "$BUILD_DIR/res" -o "$BUILD_DIR/compiled-res.zip"
"$AAPT2" link \
  -o "$BUILD_DIR/resources.apk" \
  -I "$PLATFORM_DIR/android.jar" \
  --manifest "$BUILD_DIR/AndroidManifest.xml" \
  --auto-add-overlay \
  --min-sdk-version 23 \
  --target-sdk-version 35 \
  --version-code 1 \
  --version-name 1.0.0 \
  "$BUILD_DIR/compiled-res.zip"

printf 'Compiling WebView shell and DEX...\n'
javac -source 8 -target 8 -encoding UTF-8 \
  -classpath "$PLATFORM_DIR/android.jar" \
  -bootclasspath "$PLATFORM_DIR/android.jar" \
  -d "$BUILD_DIR/classes" \
  "$BUILD_DIR/src/com/baytna/MainActivity.java"
"$D8" --release --min-api 23 \
  --lib "$PLATFORM_DIR/android.jar" \
  --output "$BUILD_DIR/dex" \
  "$BUILD_DIR/classes/com/baytna/MainActivity.class"

printf 'Packaging web assets and signing APK...\n'
cp "$BUILD_DIR/resources.apk" "$BUILD_DIR/app-unsigned.apk"
(cd "$BUILD_DIR/dex" && zip -q -u "$BUILD_DIR/app-unsigned.apk" classes.dex)
# Android WebView resolves file:///android_asset/index.html, so preserve the
# required top-level `assets/` ZIP namespace instead of flattening the web bundle.
(cd "$BUILD_DIR" && zip -q -r -u "$BUILD_DIR/app-unsigned.apk" assets)

KEYSTORE="$BUILD_DIR/debug.keystore"
keytool -genkeypair -v \
  -keystore "$KEYSTORE" \
  -storetype JKS \
  -storepass android \
  -keypass android \
  -alias androiddebugkey \
  -keyalg RSA \
  -keysize 2048 \
  -validity 10000 \
  -dname 'CN=Android Debug,O=Android,C=US' \
  >/dev/null 2>&1

"$ZIPALIGN" -f -p 4 "$BUILD_DIR/app-unsigned.apk" "$BUILD_DIR/app-aligned.apk"
"$APKSIGNER" sign \
  --ks "$KEYSTORE" \
  --ks-key-alias androiddebugkey \
  --ks-pass pass:android \
  --key-pass pass:android \
  --out "$OUTPUT" \
  "$BUILD_DIR/app-aligned.apk"
"$APKSIGNER" verify --verbose "$OUTPUT"
unzip -Z1 "$OUTPUT" | grep -qx 'assets/index.html' \
  || fail 'APK is missing assets/index.html; WebView cannot start without it'
printf 'Verified Android asset entry: assets/index.html\n'

printf '\nAPK ready: %s\n' "$OUTPUT"
sha256sum "$OUTPUT"
ls -lh "$OUTPUT"
