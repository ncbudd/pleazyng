"""Use the existing room protocol and WebSocket frame parser in both console builds."""
from pathlib import Path
from shutil import copy

ROOT = Path(__file__).resolve().parents[2]


def prepare(output, cjson):
    for name in ("party_port.cpp", "party_port.h", "party_socket.hpp"):
        copy(ROOT / "console/switch2" / name, output)
    for name in ("cJSON.c", "cJSON.h"):
        copy(cjson / name, output)
    copy(cjson / "LICENSE", output.parent / "LICENSE.cJSON")
    shared = ROOT / "ps5/native"
    (output / "party.hpp").write_text((shared / "party.hpp").read_text().replace("Pleazyng-PS5/", "Pleazyng-Switch2/"))
    socket = (shared / "party_socket.hpp").read_text()
    wire = socket[socket.index("    static Text lower"):socket.index("    void run(")]
    a = wire.index("        unsigned char digest[")
    b = wire.index("        size_t end;", a)
    wire = wire[:a] + """        unsigned char digest[20];
        unsigned len=sizeof digest;
        if(!digestKey(seed,digest))return false;
""" + wire[b:]
    wire = wire.replace("RAND_bytes(", "randomBytes(")
    if "SSL_" in wire or "EVP_" in wire or wire.count("randomBytes(") != 2:
        raise ValueError("Review the shared WebSocket adapter")
    (output / "party_wire.inc").write_text("// SPDX-License-Identifier: GPL-3.0-or-later\n" + wire)

