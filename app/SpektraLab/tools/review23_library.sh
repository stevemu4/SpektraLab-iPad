#!/bin/bash
# Run from any directory. All file operations use a private temporary directory.
set -euo pipefail
cd "$(dirname "$0")/../Sources"
d="$(mktemp -d)"
trap 'rm -rf "$d"' EXIT
export TMPDIR="$d/"
export CLANG_MODULE_CACHE_PATH="$d/modules"
swiftc -parse-as-library -O Still/EditArchive.swift ../tools/edit_archive_selftest.swift -o "$d/archives"
"$d/archives"
# Type-check the Apple framework calls without linking or generating an app.
swiftc -swift-version 5 -typecheck -target arm64-apple-ios26.0 -sdk "$(xcrun --sdk iphoneos --show-sdk-path)" \
    Pad/Import/{PadDirectImport,PadPhotos}.swift Pad/Services/PadActivity.swift ../tools/review23_library.swift
# On the host, remove only the iPad platform guard. Compile the real staging
# functions, preparation, planning and import loop against a recording destination.
sed '1d;$d' Pad/Import/PadDirectImport.swift > "$d/Direct.swift"
{
    echo 'import Foundation'
    echo 'let reviewTestRoot = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)'
    sed -n '/^enum PadPhotosImport {/,/^    \/\/\/ Photos can offer/{ /^    \/\/\/ Photos can offer/!p; }' Pad/Import/PadPhotos.swift | sed 's/FileManager.default.temporaryDirectory/reviewTestRoot/'
    echo '}'
} > "$d/Staging.swift"
swiftc -swift-version 5 -parse-as-library "$d/Direct.swift" "$d/Staging.swift" ../tools/review23_library.swift -o "$d/import"
"$d/import" "$d"
