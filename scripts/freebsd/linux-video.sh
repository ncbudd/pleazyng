#!/bin/bash
# Linux-side probe. Only this view of DRM devices and user-space drivers
# matters to the decoder. Never evaluate text supplied by a graphics driver.
set -eu
export LC_ALL=C
report() { if [[ $1 == --report ]]; then printf '%s\n' "$2" >&2; fi; }
mode=$1
selected=
best=0
shopt -s nullglob
nodes=(/dev/dri/renderD[0-9]*)
if [[ -n ${PLEAZYNG_FREEBSD_RENDER_NODE:-} ]]; then
    nodes=("$PLEAZYNG_FREEBSD_RENDER_NODE")
fi
if ! command -v vainfo >/dev/null; then
    report "$mode" "vainfo missing. Install the Linux packages in ubuntu-24.04.txt."
elif [[ ${PLEAZYNG_FREEBSD_SOFTWARE:-0} == 1 ]]; then
    report "$mode" "Software rendering and decoding requested."
else
    for node in "${nodes[@]}"; do
        if ! [[ $node =~ ^/dev/dri/renderD[0-9]+$ && -c $node && -r $node && -w $node ]]; then
            report "$mode" "$node unavailable or inaccessible"
            continue
        fi
        if ! data=$(timeout -k 1 4 vainfo --display drm --device "$node" 2>&1); then
            report "$mode" "$node VA-API query failed: $data"
            continue
        fi
        score=0
        while read -r profile rest; do
            [[ $profile == VAProfile* && $rest == *VAEntrypointVLD* ]] || continue
            report "$mode" "$node can decode $profile"
            case "$profile" in
                VAProfileHEVCMain10) score=3 ;;
                VAProfileHEVCMain) if (( score < 2 )); then score=2; fi ;;
                *) if (( score < 1 )); then score=1; fi ;;
            esac
        done <<< "$data"
        if (( score > best )); then
            best=$score
            selected=$node
        fi
        if [[ $mode != --report && $best == 3 ]]; then break; fi
    done
fi
if [[ $mode == --report ]]; then
    report "$mode" "VA-API copy-back device: ${selected:-none confirmed}"
    if [[ -c /dev/nvidiactl ]]; then report "$mode" 'NVIDIA control device visible. Check NVDEC on a real clip.'; fi
    if protocols=$(timeout -k 1 5 wayland-info 2>/dev/null); then
        for protocol in wp_color_manager_v1 wp_drm_lease_device_v1 zwp_linux_dmabuf_v1; do
            if [[ $protocols == *"'$protocol'"* ]]; then
                report "$mode" "$protocol advertised"
            else
                report "$mode" "$protocol absent"
            fi
        done
    else
        report "$mode" "Wayland protocol inventory unavailable. Check wayland-utils."
    fi
    report "$mode" "These are capabilities only. Check hwdec-current and the active output during playback."
fi
printf '%s\n' "$selected"
