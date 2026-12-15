#!/bin/bash
# Regenerates App/Resources/AppIcon.icns and docs/icon.png from tools/make-icon.swift.
set -euo pipefail
cd "$(dirname "$0")/.."

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

swift tools/make-icon.swift "$tmp/AppIcon.iconset"
mkdir -p App/Resources docs
iconutil -c icns -o App/Resources/AppIcon.icns "$tmp/AppIcon.iconset"
cp "$tmp/AppIcon.iconset/icon_256x256@2x.png" docs/icon.png   # used by README.md
echo "Wrote App/Resources/AppIcon.icns and docs/icon.png"
