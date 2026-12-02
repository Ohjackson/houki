#!/bin/sh
# Regenerates the app icon PNGs. Run from the repository root or App/.
set -e
cd "$(dirname "$0")/.."
cat Houki/BroomShape.swift Tools/MakeAppIcon.swift > "${TMPDIR:-/tmp}/houki-make-icon.swift"
swift "${TMPDIR:-/tmp}/houki-make-icon.swift" Houki/Assets.xcassets/AppIcon.appiconset
