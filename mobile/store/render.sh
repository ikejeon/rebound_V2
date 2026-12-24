#!/usr/bin/env bash
# Draws the store pictures. Needs Flutter and ImageMagick, and a Mac for the
# iPhone and iPad, whose pictures otherwise get Android's font.
set -euo pipefail
cd "$(dirname "$0")/.."
flutter test store/screenshots_test.dart
# The stores reject transparency.
for picture in store/*/*.png; do
  magick "$picture" -alpha off -strip -depth 8 "PNG24:$picture"
done
# Only Google Play's icon has to have an alpha channel.
magick ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png \
  -resize 512x512 -strip -depth 8 PNG32:store/google-play/icon.png
