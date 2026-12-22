#!/bin/sh
# Renders the website's images from the README screenshot and the app icon
# Usage: sh site/render-images.sh (from the repository root, needs ImageMagick 7)
set -eu

screenshot=docs/images/panel.png
icon=App/Assets.xcassets/AppIcon.appiconset/icon_512x512@2x.png
out=site/public
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

magick "$screenshot" -resize 1000x -strip -quality 82 "$out/assets/panel-1000.webp"
magick "$screenshot" -resize 2000x -strip -quality 80 "$out/assets/panel-2000.webp"

magick "$icon" -resize 180x180 -background '#FFFDF6' -flatten -strip "$out/apple-touch-icon.png"
magick "$icon" -resize 192x192 -strip "$out/assets/icon-192.png"
magick "$icon" -define icon:auto-resize=48,32,16 "$out/favicon.ico"

# The Visual-mode panel on the right of the screenshot, cropped off at the bottom edge of the card
magick "$screenshot" -crop 1170x1600+1360+76 +repage -resize 620x "$tmp/panel.png"
magick "$icon" -resize 300x300 "$tmp/icon.png"
magick -size 1200x630 'xc:#161618' \
    "$tmp/icon.png" -geometry +120+165 -composite \
    "$tmp/panel.png" -geometry +540+60 -composite \
    -strip "$out/og.png"
