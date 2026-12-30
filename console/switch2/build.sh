#!/usr/bin/env bash
set -euo pipefail
version=$1
out=$2
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$out"
fetch_source() {
  local repo=$1 dir=$2 sha
  sha=$(python3 -c 'import sys,json;print(json.load(open("console/switch2/lock.json"))[sys.argv[1]])' "$dir")
  [[ "$sha" =~ ^[a-f0-9]{40}$ ]]
  git init -q "$work/$dir"
  git -C "$work/$dir" fetch -q --depth=1 "https://github.com/$repo.git" "$sha"
  git -C "$work/$dir" checkout -q --detach "$sha"
  test "$(git -C "$work/$dir" rev-parse HEAD)" = "$sha"
  rm -rf "$work/$dir/.git"
}
fetch_source mizuiroame/kaivideo player
fetch_source ouncebrew/ounce-devkit devkit
fetch_source DaveGamble/cJSON cjson
app=$work/player
python3 -B console/switch2/prepare.py "$app" "$work/cjson"
# Exercise the same protocol, timing and WebSocket implementation over loopback TLS.
# The fixture's custom CA and relay are available only in this host test executable.
cc -c "$app/source/cJSON.c" -o "$work/cjson.o"
g++ -std=c++17 -Wall -Wextra -Werror -fno-rtti -fno-exceptions -DPLZ_RELAY_TEST \
  -I"$app/source" "$app/source/party_port.cpp" console/tests/party.cpp "$work/cjson.o" \
  -pthread -lcurl -lcrypto -o "$work/test-room"
/usr/bin/python3 console/tests/party_relay.py "$work/test-room"
cc -std=c11 -Wall -Wextra -I"$app/source" console/video/test.c -o "$work/fel-test" \
  $(pkg-config --cflags --libs libavcodec libavutil) -lm
"$work/fel-test"
python3 - "$app/source/gfx_gl.c" "$work/hdr.frag" <<'PY'
import ast, pathlib, sys
source = pathlib.Path(sys.argv[1]).read_text()
literals = source.split('const char *const VIDEO_HDR_FRAGMENT_SHADER =', 1)[1].split('// A video program',1)[0]
shader = ''.join(ast.literal_eval(line.split('//')[0].strip().rstrip(';')) for line in literals.splitlines() if line.strip().startswith('"'))
pathlib.Path(sys.argv[2]).write_text(shader)
PY
glslangValidator "$work/hdr.frag"
convert assets/branding/pleazyng-approved.png -background '#101218' -alpha remove -alpha off \
  -resize '256x256!' -strip -interlace none -quality 94 "$app/icon.jpg"
convert assets/branding/pleazyng-approved.png -resize '144x144!' -strip "PNG32:$app/data/about_icon.png"
mkdir -p "$work/pleazyng/ps5/native"
cp LICENSE "$work/pleazyng/"
mkdir -p "$work/pleazyng/console"
cp -r console/{common,switch2,video,tests} "$work/pleazyng/console/"
cp ps5/native/{dv_base.h,fel.hpp,motion_weights.hpp,party.hpp,party_socket.hpp} "$work/pleazyng/ps5/native/"
cp console/switch2/NOTICE "$app/NOTICE.pleazyng"
# Include the exact modified player, attribution, build recipes, toolchain
# references and the source of every Pleazyng component linked into the NRO.
sed -i -E 's/^TARGET[[:space:]]*:=.*/TARGET := pleazyng-switch2/;s/^APP_TITLE[[:space:]]*:=.*/APP_TITLE := Pleazyng/;s/^APP_AUTHOR[[:space:]]*:=.*/APP_AUTHOR := Snape Technologies/;s/^APP_VERSION[[:space:]]*:=.*/APP_VERSION := '"$version"'/' "$app/Makefile"
tar -C "$work" -czf "$out/pleazyng-switch2-source.tar.gz" player devkit pleazyng
docker build -t ounce-devkit:latest "$work/devkit"
docker build -t kaivideo-devkit:before-smb "$app/ffmpeg"
docker build -t pleazyng-switch2:build "$app/smb"
docker run --rm --user "$(id -u):$(id -g)" --network none -v "$app:/build/kaivideo" -w /build/kaivideo \
  pleazyng-switch2:build make -j2
install -m644 "$app/pleazyng-switch2.nro" "$out/"
