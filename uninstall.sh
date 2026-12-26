#!/bin/bash
set -euo pipefail

project="$(cd "$(dirname "$0")" && pwd -P)"
applications="${NYACOMPANION_APPLICATIONS_DIR:-$HOME/Applications}"
destination="$applications/NyaCompanion.app"
tool="$destination/Contents/MacOS/NyaCompanion"
trash="${NYACOMPANION_TRASH_DIR:-$HOME/.Trash}"
[[ "$applications" = /* && "$trash" = /* ]] || { printf 'Paths must be absolute.\n' >&2; exit 1; }
if [[ -e "$destination" || -L "$destination" ]]; then
    existing_id="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$destination/Contents/Info.plist" 2>/dev/null || true)"
    if [[ -L "$destination" || "$existing_id" != "local.nyacompanion.desktop" ]]; then
        printf 'A different application already uses %s\n' "$destination" >&2
        exit 1
    fi
    mkdir -p "$trash"
else
    tool="$project/dist/NyaCompanion.app/Contents/MacOS/NyaCompanion"
fi
if [[ ! -x "$tool" ]]; then
    printf 'Build the companion to run its hook removal tool.\n' >&2
    exit 1
fi
"$tool" --configure-hooks remove "$destination/Contents/MacOS/NyaCompanion"
if [[ -d "$destination" ]]; then
    moved="$trash/NyaCompanion-$(/bin/date +%Y%m%d-%H%M%S)-$(/usr/bin/uuidgen).app"
    mv "$destination" "$moved"
    printf 'Moved the application to %s\n' "$moved"
fi
