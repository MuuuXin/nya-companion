#!/bin/bash
set -euo pipefail

project="$(cd "$(dirname "$0")" && pwd -P)"
bundle="$project/dist/NyaCompanion.app"
applications="${NYACOMPANION_APPLICATIONS_DIR:-$HOME/Applications}"
destination="$applications/NyaCompanion.app"
[[ "$applications" = /* ]] || { printf 'Applications path must be absolute.\n' >&2; exit 1; }

case "${1:-}" in
    "") "$project/build.sh" ;;
    --skip-build) ;;
    *) printf 'Usage: install.sh [--skip-build]\n' >&2; exit 1 ;;
esac
/usr/bin/codesign --verify --strict "$bundle"
mkdir -p "$applications"
if [[ -e "$destination" || -L "$destination" ]]; then
    existing_id="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$destination/Contents/Info.plist" 2>/dev/null || true)"
    if [[ -L "$destination" || "$existing_id" != "local.nyacompanion.desktop" ]]; then
        printf 'A different application already uses %s\n' "$destination" >&2
        exit 1
    fi
fi
stage="$(mktemp -d "$applications/.nya-companion-install.XXXXXXXX")"
trap 'rm -rf "$stage"' EXIT
/usr/bin/ditto "$bundle" "$stage/NyaCompanion.app"
/usr/bin/codesign --verify --strict "$stage/NyaCompanion.app"
if [[ -e "$destination" ]]; then
    mv "$destination" "$stage/previous.app"
fi
if ! mv "$stage/NyaCompanion.app" "$destination"; then
    if [[ -e "$stage/previous.app" ]]; then mv "$stage/previous.app" "$destination"; fi
    exit 1
fi
if ! "$destination/Contents/MacOS/NyaCompanion" --configure-hooks install "$destination/Contents/MacOS/NyaCompanion"; then
    mv "$destination" "$stage/failed.app"
    if [[ -e "$stage/previous.app" ]]; then mv "$stage/previous.app" "$destination"; fi
    exit 1
fi
if ! /usr/bin/swift "$project/scripts/set-app-icon.swift" "$destination" "$project/resources/app/AppIcon.png"; then
    printf '已安装 NyaCompanion，Finder 仍使用系统默认图标。\n' >&2
fi
printf 'Installed %s\n' "$destination"
printf 'Review PermissionRequest and PreModelRequest for NyaCompanion in Codex Settings → Hooks.\n'
