#!/bin/zsh
# Builds Lidwink.app, and Lidwink.dmg unless NO_DMG=1
set -e
cd "$(dirname "$0")/.."
ROOT="$(pwd)"
BUILD="$ROOT/build"
APP="$BUILD/Lidwink.app"

echo "==> Cleaning"
rm -rf "$BUILD"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

echo "==> Building MediaRemote adapter helper"
# Same sources and flags as its CMakeLists.txt, with clang alone so CMake isn't needed.
ADAPTER="$ROOT/third_party/mediaremote-adapter"
[ -f "$ADAPTER/CMakeLists.txt" ] || git -C "$ROOT" submodule update --init --recursive
FRAMEWORK="$APP/Contents/Resources/MediaRemoteAdapter.framework"
mkdir -p "$FRAMEWORK/Versions/A/Resources"
clang -dynamiclib -fobjc-arc -fvisibility=default -O2 -arch arm64 -arch x86_64 -mmacosx-version-min=14.0 \
  -I "$ADAPTER/include" -I "$ADAPTER/src" "$ADAPTER"/src/adapter/*.m "$ADAPTER"/src/private/*.m "$ADAPTER"/src/utility/*.m \
  -framework Foundation -framework AppKit -framework UniformTypeIdentifiers \
  -install_name @rpath/MediaRemoteAdapter.framework/Versions/A/MediaRemoteAdapter \
  -o "$FRAMEWORK/Versions/A/MediaRemoteAdapter"
ln -s A "$FRAMEWORK/Versions/Current"
ln -s Versions/Current/MediaRemoteAdapter "$FRAMEWORK/MediaRemoteAdapter"
ln -s Versions/Current/Resources "$FRAMEWORK/Resources"
plutil -create xml1 "$FRAMEWORK/Versions/A/Resources/Info.plist"
for kv in CFBundleIdentifier=com.vandenbe.MediaRemoteAdapter CFBundleName=MediaRemoteAdapter CFBundleExecutable=MediaRemoteAdapter CFBundlePackageType=FMWK CFBundleShortVersionString=0.1 CFBundleVersion=0.1.0; do
  plutil -insert "${kv%%=*}" -string "${kv#*=}" "$FRAMEWORK/Versions/A/Resources/Info.plist"
done

echo "==> Compiling Swift"
# What the App Intents step below needs the compiler to write down.
echo '["AppIntent","EntityQuery","AppEntity","TransientEntity","AppEnum","AppShortcutsProvider","AppShortcutProviding","AnyResolverProviding","AppIntentsPackage","DynamicOptionsProvider"]' > "$BUILD/protocols.json"
for ARCH in arm64 x86_64; do
  swiftc -O ${DEBUG:+-DDEBUG} -swift-version 5 -module-name Lidwink \
    -target "$ARCH-apple-macosx14.0" \
    -wmo -emit-const-values-path "$BUILD/$ARCH.swiftconstvalues" \
    -Xfrontend -const-gather-protocols-file -Xfrontend "$BUILD/protocols.json" \
    -o "$BUILD/Lidwink-$ARCH" "$ROOT"/src/*.swift
  strip -STx "$BUILD/Lidwink-$ARCH"   # debug names only; takes about 2 MB off the download
done
lipo -create "$BUILD/Lidwink-arm64" "$BUILD/Lidwink-x86_64" -output "$APP/Contents/MacOS/Lidwink"

echo "==> Generating app icon"
ICONSET="$BUILD/AppIcon.iconset"
mkdir -p "$ICONSET"
# assets/AppIcon.png is the 1024px master (drawn by scripts/icon.swift).
for spec in 16:icon_16x16 32:icon_16x16@2x 32:icon_32x32 64:icon_32x32@2x 128:icon_128x128 256:icon_128x128@2x 256:icon_256x256 512:icon_256x256@2x 512:icon_512x512 1024:icon_512x512@2x; do
  sips -z ${spec%%:*} ${spec%%:*} "$ROOT/assets/AppIcon.png" --out "$ICONSET/${spec##*:}.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

echo "==> Writing Info.plist"
cp "$ROOT/assets/Info.plist" "$APP/Contents/Info.plist"
plutil -lint "$APP/Contents/Info.plist"

echo "==> Bundling MediaRemote adapter"
cp "$ADAPTER/bin/mediaremote-adapter.pl" "$APP/Contents/Resources/"
cp "$ADAPTER/LICENSE" "$APP/Contents/Resources/MediaRemoteAdapter-LICENSE"
cp "$ROOT/third_party/skylight-reference/LICENSE" "$APP/Contents/Resources/SkyLightWindow-LICENSE"
cp "$ROOT/LICENSE" "$APP/Contents/Resources/LICENSE"

echo "==> App Intents metadata"
if xcrun --find appintentsmetadataprocessor >/dev/null 2>&1; then
  ls "$ROOT"/src/*.swift > "$BUILD/sources.txt"
  echo "$BUILD/arm64.swiftconstvalues" > "$BUILD/constvalues.txt"
  xcrun appintentsmetadataprocessor --module-name Lidwink --platform-family macOS \
    --deployment-target 14.0 --target-triple arm64-apple-macosx14.0 \
    --sdk-root "$(xcrun --show-sdk-path)" --toolchain-dir "$(xcode-select -p)/Toolchains/XcodeDefault.xctoolchain" \
    --xcode-version "$(xcodebuild -version | awk '/Build version/{print $3}')" \
    --binary-file "$APP/Contents/MacOS/Lidwink" --output "$APP/Contents/Resources" \
    --source-file-list "$BUILD/sources.txt" --swift-const-vals-list "$BUILD/constvalues.txt" --force
else
  echo "Native App Intents discovery requires full Xcode. lidwink:// Shortcuts actions remain available."
fi

echo "==> Code signing"
# Developer ID (notarisable) if LIDWINK_SIGN_IDENTITY is set; otherwise the free,
# self-made "Lidwink Self-Signed" identity when it's in the keychain (a stable
# identity, so macOS keeps Lidwink's permissions across updates); else ad hoc.
if [[ -n "${LIDWINK_SIGN_IDENTITY:-}" ]]; then
  codesign --force --options runtime --sign "$LIDWINK_SIGN_IDENTITY" --timestamp "$APP/Contents/Resources/MediaRemoteAdapter.framework"
  codesign --force --options runtime --entitlements "$ROOT/assets/Lidwink.entitlements" --sign "$LIDWINK_SIGN_IDENTITY" --timestamp "$APP"
elif security find-identity -p codesigning 2>/dev/null | grep -q "Lidwink Self-Signed"; then
  for target in "$APP/Contents/Resources/MediaRemoteAdapter.framework" "$APP"; do
    codesign --force --sign "Lidwink Self-Signed" --timestamp=none "$target"
  done
else
  codesign --force --sign - --timestamp=none "$APP/Contents/Resources/MediaRemoteAdapter.framework"
  codesign --force --sign - --timestamp=none "$APP"
fi
codesign -v --deep "$APP"

# notarytool can exit 0 for a rejected upload, so read the verdict and show Apple's log.
notarize() {
  local out id
  out="$(xcrun notarytool submit "$1" --keychain-profile "$LIDWINK_NOTARY_PROFILE" --wait 2>&1)" || { echo "$out"; exit 1; }
  echo "$out"
  if ! grep -q "status: Accepted" <<< "$out"; then
    id="$(awk '/ id:/{print $2; exit}' <<< "$out")"
    xcrun notarytool log "$id" --keychain-profile "$LIDWINK_NOTARY_PROFILE"
    exit 1
  fi
}

if [[ -n "${LIDWINK_NOTARY_PROFILE:-}" ]]; then
  [[ -n "${LIDWINK_SIGN_IDENTITY:-}" ]] || { echo "Notarising needs LIDWINK_SIGN_IDENTITY too."; exit 1; }
  echo "==> Notarising the app"
  ditto -c -k --keepParent "$APP" "$BUILD/Lidwink.zip"
  notarize "$BUILD/Lidwink.zip"
  xcrun stapler staple "$APP"   # so it opens offline once it's out of the disk image
fi

if [[ -n "${NO_DMG:-}" ]]; then echo "==> Done: $APP"; exit 0; fi

echo "==> Building DMG"
DIST="$ROOT/dist"
STAGE="$DIST/stage"
rm -rf "$DIST"
mkdir -p "$STAGE"
ditto "$APP" "$STAGE/Lidwink.app"
ln -sfn /Applications "$STAGE/Applications"
cp "$ROOT/docs/GETTING-STARTED.md" "$STAGE/Getting Started.md"
hdiutil create -ov -volname "Lidwink" \
  -srcfolder "$STAGE" \
  -format UDZO \
  "$ROOT/Lidwink.dmg"
rm -rf "$STAGE"

if [[ -n "${LIDWINK_SIGN_IDENTITY:-}" ]]; then
  codesign --force --sign "$LIDWINK_SIGN_IDENTITY" --timestamp "$ROOT/Lidwink.dmg"
fi
if [[ -n "${LIDWINK_NOTARY_PROFILE:-}" ]]; then
  echo "==> Notarising the disk image"
  notarize "$ROOT/Lidwink.dmg"
  xcrun stapler staple "$ROOT/Lidwink.dmg"
fi

if [[ -f "$HOME/.lidwink/update-signing-key" ]]; then
  echo "==> Signing update (Ed25519)"
  swift "$ROOT/scripts/sign_update.swift" sign "$ROOT/Lidwink.dmg" > "$ROOT/Lidwink.dmg.sig"
fi

echo "==> Done"
ls -lh "$ROOT/Lidwink.dmg"
