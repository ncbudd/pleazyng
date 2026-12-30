"""Exercise the real Switch room client against a disposable local TLS relay."""
import asyncio
import json
import os
from pathlib import Path
import ssl
import subprocess
import sys
import tempfile
import time

import websockets


async def test(binary, folder, mode):
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(folder / "cert.pem", folder / "key.pem")
    complete = asyncio.Event()
    errors = []

    async def serve(ws, *args):
        try:
            assert (ws.request.path if hasattr(ws, "request") else ws.path) == "/v1/ws"
            async def take(kind):
                while True:
                    message = json.loads(await asyncio.wait_for(ws.recv(), timeout=5))
                    if message["type"] == "ping":
                        await ws.send(json.dumps(dict(type="pong", id=message["id"], serverTime=int(time.monotonic()*1000))))
                    elif message["type"] == kind:
                        return message
                    else:
                        assert message["type"] == "status"

            create = mode == "create"
            hello = await take("create" if create else "join")
            assert hello["client"].startswith("Pleazyng-Switch2/") and hello["name"] == "Name"
            if not create:
                assert hello["code"] == "23A456"
            peer = dict(peerId="user", host=create, name="Name", connected=True, player="idle")
            people = [peer] if create else [peer, dict(peer, peerId="owner", host=True)]
            room = dict(code="23A456", rev=1, epoch=0 if create else 1, participants=people,
                        phase="idle" if create else "paused", rate=1, waitingOn=[], locked=False,
                        control="host", atMs=0, positionMs=0)
            media = dict(title="Other" if mode == "mismatch" else "Episode", kind="video", durationMs=60000)
            response = json.dumps(dict(type="joined", room=room, media=None if create else media,
                                       code=room["code"], you=dict(peerId="user", token="a"*43),
                                       serverTime=int(time.monotonic()*1000)))
            await ws.send([response[:11], response[11:]])
            if mode == "mismatch":
                complete.set()
                await ws.wait_closed()
                return
            if create:
                desc = await take("setMedia")
                assert desc["media"] == media and desc["positionMs"] == 0
            room.update(type="room", media=media, epoch=1, rev=2, phase="playing",
                        positionMs=2300, atMs=int(time.monotonic()*1000))
            await ws.send(json.dumps(room))
            for _ in range(10):
                current = await take("status")
                if current["epoch"] == 1 and current["player"] == "ready":
                    assert current["match"] == {"state": "matched", "deltaMs": 0}
                    break
            else:
                raise AssertionError("no ready status")
            await asyncio.sleep(.15)
            await ws.send(json.dumps(dict(room, rev=3, phase="paused", positionMs=9400)))
            complete.set()
            await ws.wait_closed()
        except Exception as exc:
            errors.append(exc)

    async with websockets.serve(serve, "127.0.0.1", 0, ssl=context, close_timeout=1) as server:
        port = server.sockets[0].getsockname()[1]
        env = dict(os.environ, PLZ_TEST_RELAY=f"https://127.0.0.1:{port}")
        if mode != "cert":
            env["PLZ_TEST_CA"] = str(folder / "cert.pem")
        proc = await asyncio.create_subprocess_exec(binary, mode, env=env)
        status = await asyncio.wait_for(proc.wait(), timeout=12)
    if errors:
        raise errors[0]
    assert status == 0 and complete.is_set() == (mode != "cert"), (mode, status)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as temp:
        root = Path(temp)
        subprocess.run(["openssl", "req", "-x509", "-newkey", "rsa:2048", "-days", "1", "-nodes",
                        "-keyout", str(root / "key.pem"), "-out", str(root / "cert.pem"),
                        "-subj", "/CN=localhost", "-addext", "subjectAltName=IP:127.0.0.1"],
                       check=True, stderr=subprocess.DEVNULL)
        for case in ("cert", "mismatch", "join", "create"):
            asyncio.run(test(sys.argv[1], root, case))
            print("Switch 2 TLS room integration passed", case)
