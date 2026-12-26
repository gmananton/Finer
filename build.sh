#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
out="${1:-$PWD/build}"
mkdir -p "$out"
out="$(cd "$out" && pwd)"
stage="$(mktemp -d "${TMPDIR:-/tmp}/Finer-build.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
export CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-$stage/cache}"
app="$stage/Finer.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Info.plist "$app/Contents/"
cp Resources/Selection.applescript Resources/Finer.icns "$app/Contents/Resources/"
shopt -s nullglob
for dir in Resources/*.lproj; do
    ditto "$dir" "$app/Contents/Resources/$(basename "$dir")"
done
shopt -u nullglob
# Keep the original .icns for older systems. Compile the native icon separately
# so the generated fallback doesn't overwrite the supplied 10-size icon.
if xcrun --find ictool >/dev/null 2>&1 && xcrun --find actool >/dev/null 2>&1; then
    mkdir -p "$stage/icons"
    xcrun actool "$PWD/Resources/Finer.icon" --compile "$stage/icons" --app-icon Finer \
        --output-partial-info-plist "$stage/icon.plist" --platform macosx \
        --minimum-deployment-target 13.0 --target-device mac --output-format human-readable-text
    cp "$stage/icons/Assets.car" "$app/Contents/Resources/"
else
    plutil -remove CFBundleIconName "$app/Contents/Info.plist"
    printf 'Icon Composer недоступен. Используется Finer.icns.\n' >&2
fi
extension="$app/Contents/PlugIns/FinerCreate.appex"
mkdir -p "$extension/Contents/MacOS"
cp FinderExtension/Info.plist "$extension/Contents/"
for key in CFBundleVersion CFBundleShortVersionString LSMinimumSystemVersion; do
    plutil -insert "$key" -string "$(plutil -extract "$key" raw Info.plist)" "$extension/Contents/Info.plist"
done
plutil -lint "$extension/Contents/Info.plist"
for arch in arm64 x86_64; do
    xcrun swiftc -swift-version 5 -O -whole-module-optimization -target "$arch-apple-macosx13.0" \
        -parse-as-library -application-extension -Xlinker -e -Xlinker _NSExtensionMain \
        -module-name FinerCreate Sources/{Localization,CreateRequest}.swift FinderExtension/FinderSync.swift \
        -o "$stage/extension-$arch"
    xcrun swiftc -swift-version 5 -O -whole-module-optimization -target "$arch-apple-macosx13.0" \
        -module-name Finer Sources/*.swift -o "$stage/$arch"
done
xcrun lipo -create "$stage/extension-arm64" "$stage/extension-x86_64" -output "$extension/Contents/MacOS/FinerCreate"
codesign --force --sign - --options runtime --entitlements FinderExtension/Entitlements.plist "$extension"
xcrun lipo -create "$stage/arm64" "$stage/x86_64" -output "$app/Contents/MacOS/Finer"
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - --options runtime --entitlements Entitlements.plist "$app"
codesign --verify --strict "$app"
ditto "$app" "$out/Finer.app"
codesign --verify --deep --strict --verbose=2 "$out/Finer.app"
printf 'Готово  %s/Finer.app\n' "$out"
