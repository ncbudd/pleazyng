# HD detail on TVs

**HD detail is experimental and off by default.** Try it if an older 720p or
1080p show looks soft or noisy on a large screen. Most supported players
soften fine grain and sharpen edges. If you like the film’s original grain,
leave it off.

On LG, **10-bit video plays natively with HD detail on or off** when you use
the default player. You can leave the switch off and still get the native
10-bit playback fix.

## Compare the picture

1. Open **Settings → Playback → Video and HDR**. Select **When should I use HD detail?**
   for help specific to your player. Reading the guide leaves your setting unchanged.
2. Turn **Motion smoothing** off. Start with **HD detail** off and play a
   short scene with faces, hair or fabric in view.
3. Turn **HD detail** on, reopen the same video and replay the scene. Keep the
   same stream quality and TV picture mode for both passes.
4. Look for clearer edges without losing skin or fabric texture. If faces
   look waxy, bright outlines appear or playback stutters, turn it off.

![LG’s HD detail guide showing when to try the filter, playback requirements and how to compare scenes](hd-detail-webos.png)

## What changes on each player

| TV and player | What to expect |
| --- | --- |
| LG webOS | Eligible 8-bit SDR HD gets light grain reduction and sharpening. Keep hardware decoding enabled. A **Native · 10-bit source** message in playback statistics means the player skipped the filter as intended. |
| Samsung Tizen | The same filter can also try 10-bit HEVC SDR up to 24 fps. Keep hardware decoding enabled. If frame delivery stays too slow, the app returns to native playback. |
| Android TV, Fire TV or Apple TV with mpv | A shader filters SDR HD. Turn off ambient lighting and other shaders to try it. An explicitly selected shader takes priority. |
| Android TV or Fire TV with ExoPlayer | Lanczos upscaling helps when the screen is larger than the source. It leaves grain intact. |
| Vega | Choose **Video processing → HD detail (SDR)** instead of a motion smoothing mode. If WebGL 2 or a compatible video stream is unavailable, original playback continues. |

**4K, HDR and Dolby Vision sources skip HD detail.** A 4K TV can still use
the filter for an eligible HD source. On LG and Samsung, use a progressive,
direct-play stream up to 30 fps. Live TV, offline playback, transcodes and
interlaced video bypass the filter.

If the switch is missing, check your [video player](../plezyng/video-engines.md).
Roku’s streaming bitrate setting and HarmonyOS super resolution are separate
controls. For judder or uneven movement, see [Motion and clarity](../plezyng/motion-clarity/guide.md).
