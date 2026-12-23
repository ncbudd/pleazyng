"""Specialize Pleazyng's pinned desktop ANVIL graphs for the PS5 frame processor.

The convolutions and residual paths are fully convolutional. Use a 16-aligned
runtime shape with reflected input padding, fuse adjacent Add and Relu, pack weights
for groups of 16 output channels, and reuse buffers after the last consumer.
"""
import array
import collections
import hashlib
import json
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]
MODELS = ROOT / "assets/motion_models"
DIGEST = {
    "s": "65e871aed25b331e3a3747cf9019942121a94af71997476f5804a24b768cd0d8",
    "m": "261f95a17c865b45e4d7e2be3439d91b47315bef96e32d46f3cfc785941774fd",
}
# Relative scale only. The runtime selects the actual dimensions.
WIDTH, HEIGHT = 16, 16


def varint(data, pos):
    n = 0
    for shift in range(0, 70, 7):
        value = data[pos]
        pos += 1
        n |= (value & 127) << shift
        if value < 128:
            return n, pos
    raise ValueError("Invalid varint")


def fields(data):
    out = collections.defaultdict(list)
    pos = 0
    while pos < len(data):
        tag, pos = varint(data, pos)
        wire = tag & 7
        if wire == 0:
            value, pos = varint(data, pos)
        else:
            if wire == 2:
                length, pos = varint(data, pos)
            else:
                length = {1: 8, 5: 4}[wire]
            value = data[pos:pos + length]
            pos += length
        out[tag >> 3].append(value)
    return out


def graph(which):
    data = (MODELS / f"desktop/D_unet_v3b{which}_nomv_1080p.onnx").read_bytes()
    meta = json.loads((MODELS / "manifest.json").read_text())["models"][f"anvil-{which}-1080p"]
    digest = DIGEST[which]
    if hashlib.sha256(data).hexdigest() != digest or meta["sha256"] != digest or len(data) != meta["bytes"]:
        raise ValueError("ANVIL graph changed. Requalify operators and weights before packaging.")
    model = fields(fields(data)[7][0])
    nodes = [fields(raw) for raw in model[1]]
    initial = {t[8][0]: t for t in map(fields, model[5])}
    return nodes, initial


def compile_graph(app, which, table):
    if sys.byteorder != "little" or array.array("f").itemsize != 4:
        raise RuntimeError("Use the Linux x86-64 release toolchain")
    nodes, initial = graph(which)
    weights = array.array("f")
    layers = []
    names = {nodes[47][2][0]: 0}
    sizes = [(WIDTH, HEIGHT, 6)]
    last_conv = max(i for i, n in enumerate(nodes) if n[4][0] == b"Conv")
    for n in nodes[48:last_conv+1]:
        op = n[4][0]
        src = names[n[1][0]]
        if op == b"Add":
            layers[-1][1] = names[n[1][1]]
        elif op == b"Relu":
            layers[-1][2] = 1
        elif op in (b"Conv", b"ConvTranspose"):
            attr = {fields(v)[1][0]: fields(v)[8] for v in n[5]}
            stride = attr[b"strides"][0]
            w, h, ic = sizes[src]
            kernel = initial[n[1][1]]
            first, second, k, _ = kernel[1]
            up = op == b"ConvTranspose"
            oc = second if up else first
            assert ic == (first if up else second)
            ow, oh = (w*2, h*2) if up else (w//stride, h//stride)
            sizes.append((ow, oh, oc))
            layers.append([src, -1, 0, ow, oh, ic, oc, k, stride, len(weights)])
            weights.frombytes(initial[n[1][2]][9][0])
            raw = array.array("f", kernel[9][0])
            for block in range(0, oc, 16):
                for xy in range(k*k):
                    for c in range(ic):
                        for out in range(block, min(oc, block+16)):
                            channel = c*oc + out if up else out*ic + c
                            weights.append(raw[channel*k*k+xy])
        else:
            raise ValueError(op)
        names[n[2][0]] = len(layers)
    assert len(layers) == {"s": 36, "m": 46}[which] and sizes[-1] == (WIDTH, HEIGHT, 3)
    # Buffers have a one-pixel zero border. Reuse only identical dimensions.
    offsets, last = [], [0]*len(sizes)
    for step, row in enumerate(layers, 1):
        for index in row[:2]:
            if index >= 0:
                last[index] = step
    slots = {}
    for i, shape in enumerate(sizes):
        for offset, (old, end) in slots.items():
            if old == shape and end < i:
                break
        else:
            offset = len(slots)
        slots[offset] = (shape, last[i])
        offsets.append(offset)
    data = weights.tobytes()
    folder = app / "assets/pleazyng"
    folder.mkdir(exist_ok=True, parents=True)
    (folder / f"anvil-{which}.bin").write_bytes(data)
    # Exact input interval influencing a 16-pixel output block. All branches
    # including residuals must be included to make tiles seam-free.
    intervals = {len(layers): (0, 15)}
    for i in range(len(layers), 0, -1):
        src, skip, _, _, _, _, _, k, stride, _ = layers[i-1]
        lo, hi = intervals[i]
        for idx in (skip, src):
            if idx < 0:
                continue
            if idx == src:
                if k == 2:
                    lo, hi = lo//2, hi//2
                else:
                    lo, hi = lo*stride-k//2, hi*stride+k//2
            a, b = intervals.get(idx, (lo, hi))
            intervals[idx] = min(a, lo), max(b, hi)
    left, right = intervals[0]
    halo = (max(-left, right-15)+15)//16*16
    table.append(f"static const int plz_slots_{which}[][2]={{")
    for (w, h, ch), _ in slots.values():
        assert w == h and WIDTH % w == 0
        table.append(f"    {{{WIDTH//w},{ch}}},")
    table.extend(["};", f"static const plz_layer plz_graph_{which}[]={{"])
    for i, row in enumerate(layers, 1):
        src, skip, relu, w, h, *params = row
        values = [offsets[src], offsets[skip] if skip >= 0 else -1, offsets[i],
                  relu, WIDTH//w, HEIGHT//h, *params]
        table.append("    {" + ",".join(map(str, values)) + "},")
    table.append("};")
    table.append(f"static const plz_spec plz_{which}={{plz_graph_{which},plz_slots_{which},"
                 f"{len(layers)},{len(slots)},{len(weights)},{halo}}};")
    return hashlib.sha256(data).hexdigest()


def compile_model(app):
    table = ["// Generated by ps5/anvil.py. Width and height are divisors until binding."]
    hashes = {name: compile_graph(app, name, table) for name in DIGEST}
    (app / "include/pleazyng/anvil_graph.hpp").write_text("\n".join(table)+"\n")
    return hashes


if __name__ == "__main__":
    print(compile_model(Path(sys.argv[1])))
