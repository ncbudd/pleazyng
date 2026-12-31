# SPDX-License-Identifier: GPL-3.0-or-later
"""Independent v2 Companion peer using the Flutter framing and library crypto."""
import base64
import hashlib
import hmac
import json
import os
import socket
import struct
import subprocess
import sys

from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from cryptography.hazmat.primitives.kdf.hkdf import HKDF


def derive(key, salt, info):
    return HKDF(algorithm=hashes.SHA256(), length=32, salt=salt, info=info).derive(key)


def mac(key, message):
    return hmac.new(key, message, hashlib.sha256).digest()


def fields(*values):
    return b''.join(struct.pack('>I', len(s.encode())) + s.encode() for s in values)


def frame(op, data, last=True):
    n = len(data)
    mask = os.urandom(4)
    header = bytes([op | (128 if last else 0), 128 | min(126, n)])
    if n >= 126:
        header += struct.pack('>H', n)
    return header + mask + bytes(v ^ mask[i % 4] for i, v in enumerate(data))


def receive(file):
    op, size = file.read(2)
    assert op in (129, 130, 138) and size < 127
    return file.read(struct.unpack('>H', file.read(2))[0] if size == 126 else size)


def test(host, backend):
    address, code, installation = host.stdout.readline().split()
    if backend == 'home':
        ikm, label = fields('12', 'owner'), b'home-secret'
    elif backend == 'direct':
        ikm, label = b'office', b'direct-plex-discovery'
    else:
        ikm, label = fields('servera', 'userb'), b'jellyfin-secret'
    identity = derive(ikm, b'plezy-remote-v1', label)
    discovery = derive(identity, b'', b'discovery')
    beacon = json.loads(host.stdout.readline())
    tag = mac(discovery, b'identify|6000000').hex()
    client = 'ps5-' + installation
    assert beacon['app'] == 'plezy' and beacon['homeHash'] == tag and beacon['clientId'] == client
    assert beacon['hmac'] == mac(discovery, fields('1', tag, 'Pleazyng PS5', 'ps5', client, '5151', '192.168.1.2')).hex()
    context = 'v1.' + base64.urlsafe_b64encode(mac(identity, b'auth-context-id')[:16]).decode().rstrip('=')
    old_frame = None
    for attempt in ('unpaired', 'other-user', 'first', 'second'):
        with socket.create_connection(('127.0.0.1', int(address.split(':')[1])), timeout=4) as sock, sock.makefile('rb') as file:
            key = base64.b64encode(os.urandom(16))
            sock.sendall(b'GET /ws HTTP/1.1\r\nHost: localhost\r\nUpgrade: websocket\r\nConnection: keep-alive, Upgrade\r\n'
                         b'Sec-WebSocket-Version: 13\r\nSec-WebSocket-Key: ' + key + b'\r\n\r\n')
            accept = base64.b64encode(hashlib.sha1(key + b'258EAFA5-E914-47DA-95CA-C5AB0DC85B11').digest())
            assert b'101 Switching' in file.readline()
            headers = b''
            while True:
                line = file.readline()
                assert line
                if line == b'\r\n':
                    break
                headers += line
            assert accept in headers
            challenge = json.loads(receive(file))
            assert challenge['protocolVersion'] == 2 and challenge['hostClientId'] == client
            assert challenge['authContexts'] == [{'id': context, 'hostClientId': client}]
            nonce = os.urandom(32)
            salt = base64.b64decode(challenge['nonce']) + nonce
            user = 'plex-direct' if backend == 'direct' else 'UserB'
            if attempt == 'other-user':
                user = 'Unrelated'
            secret = derive(os.urandom(16) if attempt == 'unpaired' else bytes.fromhex(code), identity, b'plezy-remote-pairing-v2')
            proof = mac(secret, b'plezy-auth-v1|' + salt + fields(client, user, 'test', 'Bedside phone', 'android'))
            auth = json.dumps(dict(type='auth', protocolVersion=2, authContextId=context, userUUID=user,
                                   clientNonce=base64.b64encode(nonce).decode(), clientIdentifier='test',
                                   deviceName='Bedside phone', platform='android', authTag=proof.hex())).encode()
            sock.sendall(frame(1, auth[:80], False) + frame(0, auth[80:]))
            if attempt in ('unpaired', 'other-user'):
                assert file.read(1) == b''
                continue
            enc = AESGCM(derive(derive(secret, salt, b'plezy-session-v1'), b'', b'encryption'))
            def read(index):
                return json.loads(enc.decrypt(struct.pack('>IQ', 1, index), receive(file), None))
            def send(index, cmd):
                return frame(2, enc.encrypt(struct.pack('>IQ', 2, index), json.dumps({'t': cmd, 'd': None}).encode(), None))
            assert read(0)['type'] == 'authSuccess'
            assert read(1)['t'] == 36
            sock.sendall(frame(9, b'ok') + send(0, 34))
            assert receive(file) == b'ok' and read(2)['t'] == 35
            if attempt == 'first':
                old_frame = send(1, 0)
                sock.sendall(old_frame + send(2, 4))
                assert read(3)['t'] == 38 and read(4)['t'] == 38
                sock.sendall(old_frame)
                assert file.read(1) == b''
            else:
                sock.sendall(send(1, 7))
                assert read(3)['t'] == 38
                sock.sendall(send(2, 8))
                assert file.read(1) == b''
    assert host.wait(timeout=4) == 0


if __name__ == '__main__':
    for backend in ('home', 'direct', 'media'):
        with subprocess.Popen([sys.argv[1], backend], stdout=subprocess.PIPE, text=True) as process:
            try:
                test(process, backend)
            finally:
                if process.poll() is None:
                    process.terminate()
    print('Companion discovery, three identity types, pairing, control, reconnect and replay rejection passed')
