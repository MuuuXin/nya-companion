#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/review .build/local-cache
swiftc -module-cache-path .build/local-cache src/*/*.swift scripts/review/main.swift -o .build/review/sample
.build/review/sample "${1:-$PWD/resources}" .build/review/timeline.json
node scripts/review/export.cjs "${1:-$PWD/resources}"
