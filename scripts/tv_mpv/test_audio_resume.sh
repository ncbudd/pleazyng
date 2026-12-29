#!/usr/bin/env bash
# Use the pinned TV recipe and mpv source from check_native_patch_stacks.py.
# Build the real resume functions against host devices with deterministic timing.
set -eo pipefail
tv="$(cd "$(dirname "$0")" && pwd)"
SCRIPT_DIR="$1/scripts"
tree="$2"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

cp "$tv/video-options.sh" "$SCRIPT_DIR/shared/_user_overrides.sh"
source "$SCRIPT_DIR/shared/_helpers.sh"
source "$SCRIPT_DIR/shared/_versions.sh"
source "$SCRIPT_DIR/shared/_audio_only.sh"
cp -R "$tree" "$work/common"
apply_mpv_patches_common "$work/common"
patch -d "$work/common" --batch --fuzz=0 -p1 -i "$tv/sw-subtitles.patch"
for target in webos tizen; do
    src="$work/$target"
    cp -R "$work/common" "$src"
    if [[ "$target" == webos ]]; then
        python3 "$tv/install_ndl.py" "$src"
    else
        python3 "$tv/install_steam_hevc_hdr.py" "$src"
        python3 "$tv/install_hdr_video.py" "$src"
        python3 "$1/patches/mpv/tizen/patch_ao_tizen.py" "$src"
    fi
    patch -d "$src" --batch --fuzz=0 --forward -p1 -i "$tv/$target-audio-resume.patch"
    buffer="$src/audio/out/buffer.c"
    sed -n '/^void ao_set_paused(/,/^}/p' "$buffer" > "$src/pause.inc"
    if [[ "$target" == webos ]]; then
        sed -n '/^struct pause_pcm {/,/^struct buffer_state {/p' "$buffer" | sed '$d' > "$src/pcm.inc"
        sed -n '/^double ao_get_delay(/,/^}/p' "$buffer" > "$src/delay.inc"
    else
        sed -n '/^static int ao_read_data_locked(/,/^}/p' "$buffer" > "$src/read.inc"
        sed -n '/^#define CHUNK_MS /,/^static void uninit(/{ /^static void uninit(/!p; }
                /^static void device_pause(/,/^}/p
                /^static void start(/,/^}/p
                /^static bool set_pause(/,/^}/p' "$src/audio/out/ao_tizen.c" > "$src/tizen.inc"
    fi
    cc -std=c11 -Wall -Wextra -Werror -D"TEST_${target^^}" -I"$src" \
        "$tv/test_audio_resume.c" -lm -o "$src/audio-test"
    "$src/audio-test"
done
