#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/bootstrap.sh
export PATH="$PWD/.tools/blood/bin:$PATH"
app=build/Kairo.app
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
blood build "$@" kairo.main -o build/kairo-bin
cp packaging/Info.plist "$app/Contents/"
mv build/kairo-bin "$app/Contents/MacOS/Kairo"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
