#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
player=$(realpath "$1")
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
flags=("-I$player/core/include" "-I$player/include" "-I$player/ui/include" "-I$player/ui_rml/include" "-I$player/addons/include")
read -ra media <<< "$(pkg-config --cflags --libs libxml-2.0 libavformat libavcodec libavutil libswscale zlib)"
gcc -std=c11 -I"$player/addons/include" -c "$player/addons/src/cJSON.c" -o "$tmp/json.o"
g++ -std=c++17 -pthread ps5/tests/hub.cpp "$tmp/json.o" "${flags[@]}" "${media[@]}" -o "$tmp/controller"
(cd "$tmp" && ./controller)
for color in red blue; do
  ffmpeg -nostdin -v error -f lavfi -i "color=$color:s=160x90:r=12" -t 3 -c:v mpeg4 "$tmp/$color.mp4"
done
g++ -std=c++17 -pthread ps5/tests/multiview.cpp "${media[@]}" -o "$tmp/multiview"
"$tmp/multiview" "$tmp/red.mp4" "$tmp/blue.mp4"
