# Short 4K playback inputs

These six silent 24-picture MP4 files are test patterns. The pinned decoder
reads the actual container, timestamps, base pictures, RPU and any nested
enhancement pictures. These inputs can expose regressions in the native
pipeline. They do not establish artistic fidelity or HDMI interoperability.

All pictures are generated locally. The Profile 7 metadata derives from
[quietvoid's MIT-licensed test vector](https://github.com/quietvoid/dovi_tool/blob/ef85991cfc31e26bc3ffed76364965f29f9fd281/assets/tests/fel_orig.bin).
See dovi_tool-LICENSE.txt. The generator verifies the 384-byte source before
use. The Profile 8 generators create the metadata directly or with dovi_tool.
These files use dovi_tool 2.3.5 and libx265. Encoder revisions may produce
different compressed bytes.

To regenerate, use empty output directories with the following commands
from the repository root. Copy the generated MP4s here after validation.

```sh
tools=tools/dv-engine
python3 "$tools/generate_synthetic_p7.py" --portable --frame-markers --frames 24 --bframes 1 --el-type FEL --out-dir fel
python3 "$tools/generate_synthetic_p7.py" --portable --frame-markers --frames 24 --bframes 0 --el-type MEL --out-dir mel
for p in 8.1 8.2 8.4; do
  python3 "$tools/generate_synthetic_p8.py" "Profile-$p.mp4" --profile "$p" --seconds 1 --compact
done
python3 "$tools/generate_synthetic_p8.py" Profile-8.4-DVB.mp4 --profile 8.4 --seconds 1 --compact --dvb
```

The two 8.4 samples exercise explicit HLG and alternative-transfer SEI.
They should produce the same packed rows. The 8.2 sample exercises the
legacy BT.709 base. Profile 7 runs at 24000/1001 fps, Profile 8 at 24 fps.
