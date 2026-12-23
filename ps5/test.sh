#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
g++ -std=c++17 -Wall -Wextra -Werror -pedantic ps5/tests/home.cpp -o "$tmp/home"
"$tmp/home"
g++ -std=c++17 -Wall -Wextra -Werror -pedantic ps5/tests/video_textures.cpp -o "$tmp/video-textures"
"$tmp/video-textures"
python3 -B -m unittest discover -s ps5/tests -v
bash -n ps5/build.sh
bash ps5/tests/reader.sh
