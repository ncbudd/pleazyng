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


MUSIC_PEERS = {
    'music-peer': ('jellyfin', 'ServerA', 'user1'),
    'emby-peer': ('emby', 'ServerA', 'user2'),
    'plex-peer': ('plex', 'first', 'owner'),
}


def music_exchange(sock, send, read, backend):
    provider, machine, user = MUSIC_PEERS[backend]
    plex = provider == 'plex'
    sock.sendall(send(1, 36, dict(name='Phone', musicHistoryVersion=1, musicGroupVersion=1, musicCastPickerVersion=1)))
    sent, received = 2, 3

    def request(op, **fields):
        nonlocal sent, received
        token = os.urandom(16).hex()
        raw = json.dumps(dict(op=op, **fields), ensure_ascii=False, separators=(',', ':')).encode()
        chunks = [raw[i:i+16384] for i in range(0, len(raw), 16384)]
        for i, data in enumerate(chunks):
            sock.sendall(send(sent, 47, dict(v=1, id=token, reply=False, i=i, n=len(chunks),
                                           data=base64.b64encode(data).decode())))
            sent += 1
            assert read(received)['t'] == 38
            received += 1
        total, parts = None, []
        while total is None or len(parts) < total:
            message = read(received)
            received += 1
            frame = message['d']
            assert message['t'] == 47 and frame['v'] == 1 and frame['id'] == token and frame['reply'] is True
            if total is None:
                total = frame['n']
            assert 1 <= total == frame['n'] <= 256 and frame['i'] == len(parts)
            parts.append(base64.b64decode(frame['data'], validate=True))
        return json.loads(b''.join(parts))

    assert request('state')['empty']
    sock.sendall(send(sent, 4))
    sent += 1
    assert read(received)['t'] == 38
    assert read(received+1) == {'t': 49, 'd': {'version': 1}}
    received += 2
    # Opt in for this encrypted session, then choose a result by revision.
    for kind, data in [(50, dict(version=1, enabled=True)), (3, None),
                       (50, dict(version=1, id=1, results=[dict(title='Example', artist='Fixture')])),
                       (2, None), (50, dict(version=1, id=2, playing=True, title='Example')),
                       (50, dict(version=1, enabled=False))]:
        sock.sendall(send(sent, kind, data))
        sent += 1
        assert read(received)['t'] == 38
        received += 1
        if kind in (3, 2):
            action = read(received)
            received += 1
            assert action['t'] == 50
            expected = (dict(version=1, id=1, action='search', term='synthetic') if kind == 3 else
                        dict(version=1, id=2, action='play', revision=1, index=0))
            assert action['d'] == expected
    # Exercise the full transfer limit, including duplicate catalog items.
    tracks = [dict(id='22' if i % 2 else '11', server=machine, backend=provider,
                   title=f'Track {i} 🎧', album='Session', duration=9000) for i in range(4096)]
    queue = dict(version=1, items=tracks, order=list(reversed(range(len(tracks)))), cursor=2,
                 repeat='all', shuffled=True, playing=True, position=1250)
    ready = request('prepare', queue=queue)
    assert ready['ok'] and request('state')['empty']
    assert request('commit', ticket=ready['ticket'], position=1250, playing=False)['ok']
    state = request('state')
    assert state['position'] == 1250 and state['playing'] is False
    assert state['queue'] == dict(queue, playing=False)
    rev = state['revision']
    assert 'queue' not in request('state', revision=rev)
    paused = request('control', revision=rev, action='play', args={})
    assert paused['ok'] and paused['state']['playing']
    assert not request('control', revision=rev, action='stop', args={})['ok']
    identity = [provider, machine, 'plex.owner', 'owner'] if plex else [provider, machine, user]
    scope = hashlib.sha256(json.dumps(identity, separators=(',', ':')).encode()).hexdigest()

    def history(accounts):
        nonlocal sent, received
        query = dict(op='request', version=1, request=os.urandom(16).hex(),
                     sequence=0, accounts=accounts, before=None)
        sock.sendall(send(sent, 46, query))
        sent += 1
        assert read(received)['t'] == 38
        reply = read(received + 1)
        received += 2
        assert reply['t'] == 46 and reply['d']['request'] == query['request']
        assert reply['d']['op'] == 'page' and reply['d']['cursor'] is None
        return reply['d']['entries']

    assert history(['a' * 64]) == []
    source, = history([scope])
    assert source['account'] == scope and source['item']['id'] == '22'
    assert source['item']['backend'] == provider and source['item']['serverId'] == machine
    assert 'evo://' not in json.dumps(source) and 'Authorization' not in json.dumps(source)
    assert request('control', revision=paused['state']['revision'], action='stop', args={})['state']['empty']
    # The host fixture opens History → More → Sync with Phone. Echo its
    # original occurrence then offer a second one on the next page.
    before = None
    for seq in range(2):
        message = read(received)
        received += 1
        query = message['d']
        assert message['t'] == 46 and query['accounts'] == [scope]
        assert query['sequence'] == seq and query['before'] == before
        if seq == 0:
            entry = source
            before = [source['started'], source['id']]
        else:
            entry = dict(source, started=source['started']-5000, listened=4300,
                         id='12345678-1234-1234-1234-123456789abc',
                         item=dict(source['item'], id='11', title='Earlier'))
            before = None
        sock.sendall(send(sent, 46, dict(version=1, op='page', sequence=seq,
                                         request=query['request'], entries=[entry], cursor=before)))
        sent += 1
        assert read(received)['t'] == 38
        received += 1
    assert len(history([scope])) == 2

    # Same single-frame group messages as MusicGroupExchange, both roles.
    def publish(op, **payload):
        nonlocal sent, received
        sock.sendall(send(sent, 45, dict(version=1, op=op, group=group, **payload)))
        sent += 1
        assert read(received)['t'] == 38
        received += 1

    def expect(op):
        nonlocal received
        message = read(received)
        received += 1
        assert message['t'] == 45 and message['d']['op'] == op, message
        assert message['d']['version'] == 1
        return message['d']

    group = os.urandom(16).hex()
    small = dict(queue, items=tracks[:2], order=[1, 0], cursor=0)
    publish('prepare', snapshot=small)
    probe = expect('probe')
    assert probe['group'] == group
    publish('clock', sent=probe['sent'], received=2000, replied=2001)
    expect('ready')
    publish('anchor', sequence=1, sent=2001, snapshot=dict(small, position=3700))
    assert expect('joined')['sequence'] == 1
    publish('anchor', sequence=1, sent=2001, snapshot=dict(small, position=0, playing=False))
    publish('anchor', sequence=2, sent=900000, snapshot=dict(small, position=0, playing=False))
    aligned = request('state')
    assert len(history([scope])) == 2  # Followers must not double-count the leader.
    assert aligned['playing'] and 3700 <= aligned['position'] < 5000
    publish('anchor', sequence=2, sent=2001, snapshot=dict(small, position=2000, playing=False))
    assert expect('joined')['sequence'] == 2
    assert request('state')['position'] == 2000
    publish('anchor', sequence=3, sent=2001, snapshot=dict(small, repeat='off'))
    expect('leave')
    publish('prepare', snapshot=small)  # retired session cannot reopen
    assert not request('state')['playing']
    # Controller fixture invokes the PS5's Now Playing group action.
    sock.sendall(send(sent, 0))
    sent += 1
    assert read(received)['t'] == 38
    received += 1
    prepare = expect('prepare')
    group = prepare['group']
    assert prepare['snapshot']['items'] == small['items']
    publish('probe', sent=315)
    clock = expect('clock')
    assert clock['sent'] == 315 and clock['received'] <= clock['replied']
    publish('ready')
    anchor = expect('anchor')
    assert anchor['sequence'] == 1 and anchor['snapshot']['position'] == 2000
    publish('joined', sequence=1)
    publish('leave')


def test(host, backend):
    address, code, installation = host.stdout.readline().split()
    if backend in ('home', 'plex-peer'):
        ikm, label = fields('12', 'owner'), b'home-secret'
    elif backend == 'direct':
        ikm, label = b'office', b'direct-plex-discovery'
    else:
        ikm, label = fields('servera', MUSIC_PEERS[backend][2] if backend in MUSIC_PEERS else 'userb'), b'jellyfin-secret'
    identity = derive(ikm, b'plezy-remote-v1', label)
    discovery = derive(identity, b'', b'discovery')
    beacon = json.loads(host.stdout.readline())
    tag = mac(discovery, b'identify|6000000').hex()
    client = 'ps5-' + installation
    assert beacon['app'] == 'plezy' and beacon['homeHash'] == tag and beacon['clientId'] == client
    assert beacon['hmac'] == mac(discovery, fields('1', tag, 'Pleazyng PS5', 'ps5', client, '5151', '192.168.1.2')).hex()
    context = 'v1.' + base64.urlsafe_b64encode(mac(identity, b'auth-context-id')[:16]).decode().rstrip('=')
    old_frame = None
    for attempt in (('music',) if backend in MUSIC_PEERS else ('unpaired', 'other-user', 'first', 'second')):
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
            if attempt == 'music':
                user = MUSIC_PEERS[backend][2]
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
            def send(index, cmd, data=None):
                return frame(2, enc.encrypt(struct.pack('>IQ', 2, index), json.dumps({'t': cmd, 'd': data}).encode(), None))
            assert read(0)['type'] == 'authSuccess'
            info = read(1)
            assert info['d']['musicGroupVersion'] == 1 and info['d']['appleMusicRemoteVersion'] == 1
            assert info['t'] == 36 and info['d']['musicConnectVersion'] == 1
            assert (info['d'].get('musicHistoryVersion') == 1) == (backend in ('home', 'media', *MUSIC_PEERS))
            sock.sendall(frame(9, b'ok') + send(0, 34))
            assert receive(file) == b'ok' and read(2)['t'] == 35
            if attempt == 'music':
                music_exchange(sock, send, read, backend)
            elif attempt == 'first':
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
    if len(sys.argv) == 3 and sys.argv[2] in MUSIC_PEERS:
        with subprocess.Popen(sys.argv[1:], stdout=subprocess.PIPE, text=True) as process:
            try:
                test(process, sys.argv[2])
            finally:
                if process.poll() is None:
                    process.terminate()
        print(sys.argv[2], 'encrypted Music Connect, two-way listening history and both group roles passed')
        sys.exit(0)
    for backend in ('home', 'direct', 'media'):
        with subprocess.Popen([sys.argv[1], backend], stdout=subprocess.PIPE, text=True) as process:
            try:
                test(process, backend)
            finally:
                if process.poll() is None:
                    process.terminate()
    print('Companion discovery, three identity types, pairing, control, reconnect and replay rejection passed')
