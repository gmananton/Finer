#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
temp="$(mktemp -d "${TMPDIR:-/tmp}/Finer-check.XXXXXX")"
trap 'rm -rf "$temp"' EXIT
export CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-$temp/cache}"
xcrun swiftc -swift-version 5 Sources/{Layout,Localization,Path}.swift Tests/Paths.swift -o "$temp/check"
"$temp/check"
xcrun swiftc -swift-version 5 Sources/{Layout,Localization,Path,Measurement,SelectionReader,Finder,Preferences,Conflict}.swift Tests/main.swift -o "$temp/features"
"$temp/features"
xcrun swiftc -swift-version 5 Sources/{Localization,SwitchModel}.swift Tests/Switch.swift -o "$temp/switch"
"$temp/switch"
xcrun swiftc -swift-version 5 Sources/{Localization,DeleteShortcut,CreateRequest,CreateItem}.swift FinderExtension/FinderSync.swift Tests/FileActions.swift -o "$temp/files"
"$temp/files" "${1:-}"
if [[ "${1:-}" == "--ui" ]]; then
    xcrun swiftc -swift-version 5 Sources/{Layout,Localization,Bar,WindowMotion}.swift Tests/Panel.swift -o "$temp/panel"
    "$temp/panel"
    xcrun swiftc -swift-version 5 Sources/{Localization,SwitchModel,SwitchPanel}.swift Tests/SwitchView.swift -o "$temp/switchview"
    "$temp/switchview"
    xcrun swiftc -swift-version 5 -D FINER_TEST Sources/{Layout,Bar,Finder,Path,Movement,WindowMotion,Overlay,Measurement,Localization,Conflict,ConflictPanel,ConflictEscape}.swift Tests/Motion.swift -o "$temp/motion"
    "$temp/motion"
    sources=(Sources/[A-Z]*.swift)
    xcrun swiftc -swift-version 5 -D FINER_TEST "${sources[@]}" Tests/Interface.swift -o "$temp/ui"
    "$temp/ui"
fi
