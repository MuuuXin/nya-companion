#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
mkdir -p dist .build/local-cache
stage="$(mktemp -d "$PWD/dist/.debugger.XXXXXXXX")"
trap 'rm -rf "$stage"' EXIT
name="NyaCompanion动画调试器.app"
app="$stage/$name"
bin="$app/Contents/MacOS/NyaCompanionDebugger"
art="$app/Contents/Resources"
mkdir -p "$app/Contents/MacOS" "$art"
swiftc -target "$(uname -m)-apple-macosx13.0" -module-cache-path .build/local-cache \
    src/animation/*.swift src/interaction/*.swift src/app/{ConfigurationError,PetResources}.swift \
    src/codex/CodexState.swift src/quota/Quota.swift tools/animation-debugger/*.swift -o "$bin"
cp tools/animation-debugger/Info.plist "$app/Contents/"
cp LICENSE "$art/LICENSE"
cp -R resources/animations resources/sofa "$art/"
sips -z 512 512 resources/app/AppIcon.png --out "$stage/icon.png" >/dev/null
sips -s format icns "$stage/icon.png" --out "$art/AppIcon.icns" >/dev/null
codesign --force --sign - "$app"
codesign --verify --strict "$app"
"$bin" --check
if [[ -e "dist/$name" ]]; then mv "dist/$name" "$stage/previous.app"; fi
if ! mv "$app" "dist/$name"; then
    if [[ -e "$stage/previous.app" ]]; then mv "$stage/previous.app" "dist/$name"; fi
    exit 1
fi
echo "$PWD/dist/$name"
