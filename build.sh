#!/bin/bash
set -euo pipefail

project="$(cd "$(dirname "$0")" && pwd -P)"
resources="$project/resources"
output="$project/dist"
bundle="$output/NyaCompanion.app"
mkdir -p "$output" "$project/.build/local-cache"

# Keep compiler caches with the project so this works in a workspace sandbox.
export CLANG_MODULE_CACHE_PATH="$project/.build/local-cache"
export SWIFTPM_MODULECACHE_OVERRIDE="$CLANG_MODULE_CACHE_PATH"
swift_args=(--package-path "$project" -debug-info-format none --disable-sandbox --cache-path "$project/.build/swiftpm-cache"
    --config-path "$project/.build/swiftpm-config" --security-path "$project/.build/swiftpm-security")
swift build "${swift_args[@]}" --configuration release --product NyaCompanion
binary="$(swift build "${swift_args[@]}" --configuration release --show-bin-path)/NyaCompanion"

stage="$(mktemp -d "$output/.build.XXXXXXXX")"
trap 'rm -rf "$stage"' EXIT
staged_bundle="$stage/NyaCompanion.app"
target="$staged_bundle/Contents/Resources"
mkdir -p "$staged_bundle/Contents/MacOS" "$target/animations" "$target/sofa"
/usr/bin/install -m 755 "$binary" "$staged_bundle/Contents/MacOS/NyaCompanion"
/usr/bin/install -m 644 "$project/LICENSE" "$target/LICENSE"
/usr/bin/install -m 644 "$resources/app/Info.plist" "$staged_bundle/Contents/Info.plist"
/usr/bin/install -m 644 "$resources/animations/"{animations.json,spritesheet.png,poses.png,work-pats.png,drag-run.png,coffee.png,quota-looks.png,helpers.png,helper-trot.png} "$target/animations/"
/usr/bin/install -m 644 "$resources/sofa/"{sofa.png,sofa-pats.png,leap.png} "$target/sofa/"
/usr/bin/sips -z 512 512 "$resources/app/AppIcon.png" --out "$stage/icon-512.png" >/dev/null
/usr/bin/sips -s format icns "$stage/icon-512.png" \
    --out "$staged_bundle/Contents/Resources/AppIcon.icns" >/dev/null
"$staged_bundle/Contents/MacOS/NyaCompanion" --validate-bundle
/usr/bin/codesign --force --sign - "$staged_bundle"
/usr/bin/codesign --verify --strict "$staged_bundle"
if [[ -e "$bundle" ]]; then
    mv "$bundle" "$stage/previous.app"
fi
if ! mv "$staged_bundle" "$bundle"; then
    if [[ -e "$stage/previous.app" ]]; then mv "$stage/previous.app" "$bundle"; fi
    exit 1
fi
printf '%s\n' "$bundle"
