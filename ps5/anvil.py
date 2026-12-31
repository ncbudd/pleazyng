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
    "l": "05eb40a0f5dd12a0becb8c968570ebb60847dec1e0f76e74a9f8fd10ef0d32aa",
}
MODEL_FILE = {
    "s": "D_unet_v3bs_nomv_1080p.onnx",
    "m": "D_unet_v3bm_nomv_1080p.onnx",
    "l": "D_unet_s_nomv_1080p.onnx",
}
MODEL_META = {"s": "anvil-s-1080p", "m": "anvil-m-1080p", "l": "anvil-compact-1080p"}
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
    data = (MODELS / "desktop" / MODEL_FILE[which]).read_bytes()
    meta = json.loads((MODELS / "manifest.json").read_text())["models"][MODEL_META[which]]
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
    names = {nodes[0][1][0] if which == "l" else nodes[47][2][0]: 0}
    sizes = [(WIDTH, HEIGHT, 6)]
    last_conv = max(i for i, n in enumerate(nodes) if n[4][0] == b"Conv")

    def append_conv(src, skip, w, h, ic, oc, k, stride, up, raw, bias):
        layers.append([src, skip, 0, w, h, ic, oc, k, stride, len(weights)])
        weights.extend(bias)
        for block in range(0, oc, 16):
            for xy in range(k*k):
                for c in range(ic):
                    for out in range(block, min(oc, block+16)):
                        channel = c*oc + out if up else out*ic + c
                        weights.append(raw[channel*k*k+xy])
        sizes.append((w, h, oc))
        return len(layers)

    first_node = 0 if which == "l" else 48
    for n in nodes[first_node:last_conv+1]:
        op = n[4][0]
        src = names[n[1][0]]
        if op == b"Add":
            layers[-1][1] = names[n[1][1]]
        elif op == b"Relu":
            layers[-1][2] = 1
        elif op == b"Concat":
            attrs = [fields(raw) for raw in n[5]]
            axes = [attr[3][0] for attr in attrs if attr[1][0] == b"axis"]
            refs = tuple(names[name] for name in n[1])
            if axes != [1] or len(refs) != 2 or not all(isinstance(ref, int) for ref in refs):
                raise ValueError("Unsupported ANVIL channel concatenation")
            if sizes[refs[0]][:2] != sizes[refs[1]][:2]:
                raise ValueError("ANVIL concatenation inputs have different dimensions")
            names[n[2][0]] = refs
        elif op in (b"Conv", b"ConvTranspose"):
            attr = {fields(v)[1][0]: fields(v)[8] for v in n[5]}
            stride = attr[b"strides"][0]
            kernel = initial[n[1][1]]
            first, second, k, _ = kernel[1]
            up = op == b"ConvTranspose"
            oc = second if up else first
            base = sizes[src[0] if isinstance(src, tuple) else src]
            w, h = base[:2]
            ic = sum(sizes[index][2] for index in src) if isinstance(src, tuple) else base[2]
            assert ic == (first if up else second)
            ow, oh = (w*2, h*2) if up else (w//stride, h//stride)
            bias = array.array("f", initial[n[1][2]][9][0])
            raw = array.array("f", kernel[9][0])
            if isinstance(src, tuple):
                if up:
                    raise ValueError("Transposed convolution after concatenation is unsupported")
                left, right = src
                left_ic, right_ic = sizes[left][2], sizes[right][2]
                if left_ic + right_ic != ic:
                    raise ValueError("ANVIL concatenation channel count does not match its convolution")
                left_raw, right_raw = array.array("f"), array.array("f")
                for output in range(oc):
                    for channel in range(ic):
                        target = left_raw if channel < left_ic else right_raw
                        start = (output*ic+channel)*k*k
                        target.extend(raw[start:start+k*k])
                zero_bias = array.array("f", [0.0]) * oc
                left_dst = append_conv(left, -1, ow, oh, left_ic, oc, k, stride,
                                       False, left_raw, zero_bias)
                dst = append_conv(right, left_dst, ow, oh, right_ic, oc, k, stride,
                                  False, right_raw, bias)
            else:
                dst = append_conv(src, -1, ow, oh, ic, oc, k, stride, up, raw, bias)
            names[n[2][0]] = dst
        else:
            raise ValueError(op)
        if op in (b"Add", b"Relu"):
            names[n[2][0]] = len(layers)
    assert len(layers) == {"s": 36, "m": 46, "l": 17}[which] and sizes[-1] == (WIDTH, HEIGHT, 3)
    data = weights.tobytes()
    folder = app / "assets/pleazyng"
    folder.mkdir(exist_ok=True, parents=True)
    (folder / f"anvil-{which}.bin").write_bytes(data)
    # Keep graph edges explicit. The console plans row lifetimes for the
    # actual frame size, including each residual and long skip connection.
    table.append(f"static const plz_layer plz_graph_{which}[]={{")
    for i, row in enumerate(layers, 1):
        src, skip, relu, w, h, *params = row
        if not (0 <= src < i and -1 <= skip < i and w == h and WIDTH % w == 0):
            raise ValueError("Invalid ANVIL dependency or scale")
        values = [src, skip, i, relu, WIDTH//w, HEIGHT//h, *params]
        table.append("    {" + ",".join(map(str, values)) + "},")
    table.append("};")
    table.append(f"static const plz_spec plz_{which}={{plz_graph_{which},{len(layers)},{len(weights)}}};")
    return hashlib.sha256(data).hexdigest()


def compile_model(app):
    table = ["// Generated by ps5/anvil.py. Width and height are divisors until binding."]
    hashes = {name: compile_graph(app, name, table) for name in ("s", "m", "l")}
    (app / "include/pleazyng/anvil_graph.hpp").write_text("\n".join(table)+"\n")
    return hashes


if __name__ == "__main__":
    print(compile_model(Path(sys.argv[1])))
