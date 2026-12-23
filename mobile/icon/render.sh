#!/usr/bin/env bash
# Renders icon.svg into the Android and iOS projects. Needs ImageMagick with librsvg.
set -euo pipefail
cd "$(dirname "$0")"
android=../android/app/src/main/res
assets=../ios/Runner/Assets.xcassets
work=$(mktemp -d)
trap 'rm -r "$work"' EXIT

render() { # source, width and height, output, further options
  local source=$1 size=$2 output=$3
  shift 3
  magick -background none -density 384 "$source" -resize "$size" "$@" -strip -depth 8 "$output"
}

# iOS adds its own rounded corners and rejects transparency.
while read -r points scale; do
  size=$(awk "BEGIN {print $points * $scale}")
  render icon.svg "${size}x${size}" \
    "PNG24:$assets/AppIcon.appiconset/Icon-App-${points}x${points}@${scale}x.png" -alpha off
done <<'SIZES'
20 1
20 2
20 3
29 1
29 2
29 3
40 1
40 2
40 3
60 2
60 3
76 1
76 2
83.5 2
1024 1
SIZES

# Android 7 and earlier show these; later versions use the adaptive icon.
sed 's/id="background"/& rx="230"/' icon.svg > "$work/rounded.svg"
while read -r density size; do
  render "$work/rounded.svg" "${size}x${size}" "PNG32:$android/mipmap-$density/ic_launcher.png"
done <<'SIZES'
mdpi 48
hdpi 72
xhdpi 96
xxhdpi 144
xxxhdpi 192
SIZES

# The mark alone, on the background color of the launch screen.
sed '/id="background"/d; s/#F7F8F4/#0B5D4C/; s/#8FE0C6/#4FB596/' icon.svg > "$work/light.svg"
sed '/id="background"/d' icon.svg > "$work/dark.svg"
for theme in light dark; do
  suffix=$([ $theme = dark ] && echo Dark || true)
  for scale in 1 2 3; do
    name=LaunchImage$suffix$([ $scale = 1 ] || echo "@${scale}x").png
    render "$work/$theme.svg" "$((160 * scale))x$((160 * scale))" \
      "PNG32:$assets/LaunchImage.imageset/$name"
  done
done
