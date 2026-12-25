#!/bin/zsh
# Makes the landing page's pictures and its creature shader from the app's own code.
set -euo pipefail
cd "$(dirname "$0")/../.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
app=Sources/StickyNotesMCP
{ print 'import SwiftUI'; sed -n '/^struct FoilStar/,/^}/p' $app/Stars.swift; } > "$work/Star.swift"
cp scripts/site/assets.swift "$work/main.swift"
mkdir "$work/monitor"
cp scripts/site/monitor.swift "$work/monitor/main.swift"
swiftc -O -module-cache-path "$work/cache-monitor" -o "$work/draw-monitor" "$work/monitor/main.swift" &
swiftc -O -module-cache-path "$work/cache" -o "$work/draw" "$work/main.swift" "$work/Star.swift" \
  $app/Look.swift $app/PaperShader.swift $app/CreatureShader.swift $app/PaperRenderer.swift
wait
"$work/draw-monitor" "$work/monitor.png" 120
"$work/draw" site/images "$work/monitor.png"
python3 scripts/site/shader.py $app/CreatureShader.swift site/creature-shader.js
