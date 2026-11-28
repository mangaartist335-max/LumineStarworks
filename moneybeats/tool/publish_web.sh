#!/usr/bin/env bash
# Builds the MoneyBeats web app and drops it into the website's public/
# folder, where Vercel serves it at /moneybeats.
#
#   cd moneybeats && ./tool/publish_web.sh
#
# Then commit public/moneybeats and push. Vercel picks it up on its own.

set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
site_public="$here/../public/moneybeats"

cd "$here"

echo "Building MoneyBeats for the web (this takes a minute or so)..."
flutter build web --release \
  --base-href /moneybeats/ \
  --no-web-resources-cdn \
  --no-wasm-dry-run

out="$here/build/web"

# The standard build only needs the CanvasKit renderer. The other renderers'
# WebAssembly files, debug symbols and source maps just make the upload
# bigger, so they stay behind.
rm -rf "$out"/canvaskit/skwasm* "$out"/canvaskit/wimp* "$out"/canvaskit/webparagraph
find "$out" -name "*.symbols" -delete
rm -f "$out/flutter.js.map"

echo "Copying it into the website at public/moneybeats..."
rm -rf "$site_public"
mkdir -p "$site_public"
cp -R "$out"/. "$site_public"/

size="$(du -sh "$site_public" | cut -f1)"
echo "All set! public/moneybeats is ready ($size). Commit it and push, and Vercel does the rest."
