#!/bin/zsh
# Icon/AppIcon.svg → Icon/AppIcon.icns: the large sizes of a macOS icon set (256 and 512 pt, at 1x and 2x) drawn by
# AppKit's own SVG reader, packed by iconutil. Only the large ones: when the set carries its own 16 / 32 / 64 px images,
# macOS (26 and later) judges those small images as not filling its icon shape and shows them shrunk on a grey plate;
# from the large ones alone it makes the small sizes itself, in its own shape.
# Run it after changing the SVG, and commit both files (build.sh only copies the .icns).
set -e
cd ${0:A:h}/..
mkdir -p build
swiftc -O tools/render-svg.swift -o build/render-svg -framework AppKit
SET=build/AppIcon.iconset
rm -rf $SET; mkdir -p $SET
for s in 256 512; do
  build/render-svg Icon/AppIcon.svg $SET/icon_${s}x${s}.png $s
  build/render-svg Icon/AppIcon.svg $SET/icon_${s}x${s}@2x.png $((s * 2))
done
iconutil -c icns $SET -o Icon/AppIcon.icns
rm -rf $SET
echo made Icon/AppIcon.icns
