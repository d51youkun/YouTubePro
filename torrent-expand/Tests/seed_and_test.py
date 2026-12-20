#!/usr/bin/env python3
"""End-to-end engine test: local HTTP+UDP trackers and a Python seeder.

Creates a multi-file torrent, serves it from a Python peer, runs the
Swift harness (macOS build of the same Engine.swift) to download it,
then verifies every file byte-for-byte (SHA1). Also checks that both
trackers were hit and that the engine serves a piece back (seeding).
"""
import gzip
import hashlib
import os
import random
import socket
import struct
import subprocess
import sys
import threading
import urllib.parse
import zipfile
from http.server import BaseHTTPRequestHandler, HTTPServer

WORK = sys.argv[1] if len(sys.argv) > 1 else "/tmp/torrent-test"
HARNESS = sys.argv[2] if len(sys.argv) > 2 else "./harness"
os.makedirs(WORK, exist_ok=True)
random.seed(20261220)

# ---------- fixture payload (multi-file torrent) ----------
payload_dir = os.path.join(WORK, "payload", "TestBundle")
os.makedirs(os.path.join(payload_dir, "sub"), exist_ok=True)
files = {
    "movie.mp4": random.randbytes(3_000_000),
    "sub/notes.txt": ("hello torrent\n" * 500).encode(),
    "sub/data.bin": random.randbytes(700_000),
}
for rel, data in files.items():
    with open(os.path.join(payload_dir, rel), "wb") as f:
        f.write(data)

# zip fixture for the unit test (stored + deflated)
zip_path = os.path.join(WORK, "fixture.zip")
with zipfile.ZipFile(zip_path, "w") as z:
    z.writestr("stored.txt", "stored entry contents\n" * 100,
               compress_type=zipfile.ZIP_STORED)
    z.writestr("dir/deflated.bin", random.randbytes(200_000),
               compress_type=zipfile.ZIP_DEFLATED)
    z.writestr("dir/nested/readme.md", "# readme\n",
               compress_type=zipfile.ZIP_DEFLATED)

# ---------- build torrent ----------
def benc(x):
    if isinstance(x, int):
        return b"i" + str(x).encode() + b"e"
    if isinstance(x, bytes):
        return str(len(x)).encode() + b":" + x
    if isinstance(x, str):
        return benc(x.encode())
    if isinstance(x, list):
        return b"l" + b"".join(benc(i) for i in x) + b"e"
    if isinstance(x, dict):
        items = sorted(x.items(), key=lambda kv: kv[0].encode())
        return b"d" + b"".join(benc(k) + benc(v) for k, v in items) + b"e"
    raise TypeError(x)

def bdec(data, pos=0):
    c = chr(data[pos])
    if c == "i":
        end = data.index(b"e", pos)
        return int(data[pos+1:end]), end + 1
    if c == "l":
        pos += 1
        out = []
        while chr(data[pos]) != "e":
            v, pos = bdec(data, pos)
            out.append(v)
        return out, pos + 1
    if c == "d":
        pos += 1
        out = {}
        while chr(data[pos]) != "e":
            k, pos = bdec(data, pos)
            v, pos = bdec(data, pos)
            out[k] = v
        return out, pos + 1
    colon = data.index(b":", pos)
    ln = int(data[pos:colon])
    start = colon + 1
    return data[start:start+ln], start + ln

PIECE = 262144
ordered = sorted(files.items())  # torrent file order used below
stream = b"".join(data for _, data in ordered)
pieces = b"".join(
    hashlib.sha1(stream[i:i + PIECE]).digest()
    for i in range(0, len(stream), PIECE)
)
piece_count = len(pieces) // 20

# ---------- seeder peer ----------
seeder_sock = socket.socket()
seeder_sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
seeder_sock.bind(("127.0.0.1", 0))
seeder_sock.listen(5)
seeder_port = seeder_sock.getsockname()[1]

state = {"http_hits": 0, "udp_hits": 0, "seed_back_ok": False,
         "requests_served": 0, "handshakes": 0,
         "http_info_hash_ok": False, "udp_info_hash_ok": False,
         "pex_handshake_ok": False, "dht_get_peers": 0,
         "dht_announce_peer": 0}
info_hash_holder = {}

def recv_exact(conn, n):
    buf = b""
    while len(buf) < n:
        chunk = conn.recv(n - len(buf))
        if not chunk:
            raise ConnectionError("closed")
        buf += chunk
    return buf

def send_msg(conn, mid, payload=b""):
    conn.sendall(struct.pack(">I", 1 + len(payload)) + bytes([mid]) + payload)

def seeder_thread():
    while True:
        try:
            conn, _ = seeder_sock.accept()
        except OSError:
            return
        threading.Thread(target=serve_peer, args=(conn,), daemon=True).start()

def serve_peer(conn):
    try:
        conn.settimeout(30)
        hs = recv_exact(conn, 68)
        assert hs[0] == 19 and hs[1:20] == b"BitTorrent protocol"
        assert hs[28:48] == info_hash_holder["hash"], "infohash mismatch"
        state["handshakes"] += 1
        reserved = bytearray(8)
        reserved[5] |= 0x10  # BEP10 extension protocol
        my_hs = (bytes([19]) + b"BitTorrent protocol" + bytes(reserved)
                 + info_hash_holder["hash"] + b"-PYSEED-123456789012"[:20].ljust(20, b"0"))
        conn.sendall(my_hs)
        # bitfield: all pieces
        bits = bytearray((piece_count + 7) // 8)
        for i in range(piece_count):
            bits[i // 8] |= 1 << (7 - i % 8)
        send_msg(conn, 5, bytes(bits))
        send_msg(conn, 1)  # unchoke
        asked_back = False
        while True:
            (length,) = struct.unpack(">I", recv_exact(conn, 4))
            if length == 0:
                continue
            body = recv_exact(conn, length)
            mid, payload = body[0], body[1:]
            if mid == 6:  # request
                idx, begin, ln = struct.unpack(">III", payload[:12])
                data = stream[idx * PIECE + begin: idx * PIECE + begin + ln]
                send_msg(conn, 7, struct.pack(">II", idx, begin) + data)
                state["requests_served"] += 1
            elif mid == 4:  # have -> ask for a block back once (seeding proof)
                (idx,) = struct.unpack(">I", payload[:4])
                if not asked_back:
                    asked_back = True
                    send_msg(conn, 6, struct.pack(">III", idx, 0, 16384))
            elif mid == 7:  # piece served back to us
                idx, begin = struct.unpack(">II", payload[:8])
                expected = stream[idx * PIECE + begin: idx * PIECE + begin + 16384]
                if payload[8:] == expected:
                    state["seed_back_ok"] = True
                    print("SEED_BACK_OK", flush=True)
            elif mid == 2:  # interested
                send_msg(conn, 1)
            elif mid == 20:  # BEP10 extended
                ext_id = payload[0]
                if ext_id == 0:
                    hs_dict, _ = bdec(payload[1:])
                    pex_id = hs_dict.get(b"m", {}).get(b"ut_pex")
                    if pex_id:
                        state["pex_handshake_ok"] = True
                        print(f"PEX_HANDSHAKE_OK engine_ut_pex={pex_id}", flush=True)
                        # our extended handshake (advertise ut_pex=7)
                        send_msg(conn, 20, b"\x00" + benc(
                            {"m": {"ut_pex": 7}, "v": "py-seeder"}))
                        # ut_pex using the engine's advertised id
                        added = socket.inet_aton("127.0.0.1") + struct.pack(">H", seeder_port)
                        send_msg(conn, 20, bytes([pex_id]) + benc(
                            {"added": added, "added.f": b"\x02"}))
    except Exception as e:
        print(f"seeder peer ended: {e}", flush=True)
    finally:
        try:
            conn.close()
        except OSError:
            pass

threading.Thread(target=seeder_thread, daemon=True).start()

# ---------- HTTP tracker ----------
class TrackerHandler(BaseHTTPRequestHandler):
    def do_GET(self):
        state["http_hits"] += 1
        # info_hash must arrive as exactly the original 20 bytes
        query = urllib.parse.urlsplit(self.path).query
        # Decode percent-escapes to raw bytes ourselves: parse_qsl would
        # UTF-8-decode them lossily (replacement chars) first.
        params = {}
        for pair in query.split("&"):
            k, _, v = pair.partition("=")
            params[k] = urllib.parse.unquote_to_bytes(v)
        got = params.get("info_hash", b"")
        peer_id = params.get("peer_id", b"")
        raw_ok = all(b < 128 for b in self.path.encode("latin-1", "ignore"))
        if got == info_hash_holder["hash"] and len(peer_id) == 20 and raw_ok:
            state["http_info_hash_ok"] = True
            print("INFO_HASH_OK http", flush=True)
        else:
            print(f"INFO_HASH_BAD got={got.hex()} want={info_hash_holder['hash'].hex()}",
                  flush=True)
            body = benc({"failure reason": "bad info_hash"})
            self.send_response(200)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        peers = socket.inet_aton("127.0.0.1") + struct.pack(">H", seeder_port)
        # gzip body without Content-Encoding: engine must inflate itself
        body = gzip.compress(benc({"interval": 60, "complete": 1,
                                   "incomplete": 0, "peers": peers}))
        self.send_response(200)
        self.send_header("Content-Type", "text/plain")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)
    def log_message(self, *a):
        pass

http_server = HTTPServer(("127.0.0.1", 0), TrackerHandler)
http_port = http_server.server_address[1]
threading.Thread(target=http_server.serve_forever, daemon=True).start()

# ---------- UDP tracker ----------
udp_sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
udp_sock.bind(("127.0.0.1", 0))
udp_port = udp_sock.getsockname()[1]

def udp_thread():
    conn_id = 0x1122334455667788
    while True:
        try:
            data, addr = udp_sock.recvfrom(2048)
        except OSError:
            return
        if len(data) < 16:
            continue
        action, tx = struct.unpack(">II", data[8:16])
        if action == 0:  # connect
            udp_sock.sendto(struct.pack(">IIQ", 0, tx, conn_id), addr)
        elif action == 1:  # announce
            state["udp_hits"] += 1
            if data[16:36] == info_hash_holder["hash"]:
                state["udp_info_hash_ok"] = True
                print("INFO_HASH_OK udp", flush=True)
            resp = struct.pack(">IIII", 1, tx, 60, 0) + struct.pack(">I", 1)
            resp += socket.inet_aton("127.0.0.1") + struct.pack(">H", seeder_port)
            udp_sock.sendto(resp, addr)

threading.Thread(target=udp_thread, daemon=True).start()

# ---------- local DHT node (BEP5) ----------
dht_sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
dht_sock.bind(("127.0.0.1", 0))
dht_port = dht_sock.getsockname()[1]
DHT_ID = hashlib.sha1(b"local-dht-node").digest()

def dht_thread():
    while True:
        try:
            data, addr = dht_sock.recvfrom(65536)
        except OSError:
            return
        try:
            msg, _ = bdec(data)
        except Exception:
            continue
        if msg.get(b"y") != b"q":
            continue
        query = msg.get(b"q", b"").decode("utf-8", "ignore")
        tid = msg.get(b"t", b"\x00\x00")
        if query == "ping":
            resp = {"t": tid, "y": "r", "r": {"id": DHT_ID}}
        elif query == "find_node":
            node = DHT_ID + socket.inet_aton("127.0.0.1") + struct.pack(">H", dht_port)
            resp = {"t": tid, "y": "r", "r": {"id": DHT_ID, "nodes": node}}
        elif query == "get_peers":
            state["dht_get_peers"] += 1
            assert msg[b"a"][b"info_hash"] == info_hash_holder["hash"]
            peer = socket.inet_aton("127.0.0.1") + struct.pack(">H", seeder_port)
            resp = {"t": tid, "y": "r",
                    "r": {"id": DHT_ID, "token": b"testtoken", "values": [peer]}}
            print("DHT_GET_PEERS_OK", flush=True)
        elif query == "announce_peer":
            state["dht_announce_peer"] += 1
            resp = {"t": tid, "y": "r", "r": {"id": DHT_ID}}
            print("DHT_ANNOUNCE_PEER_OK", flush=True)
        else:
            continue
        dht_sock.sendto(benc(resp), addr)

threading.Thread(target=dht_thread, daemon=True).start()

# ---------- torrent file (announce=UDP, announce-list has both) ----------
info = {
    "name": "TestBundle",
    "piece length": PIECE,
    "pieces": pieces,
    "files": [
        {"length": len(data), "path": rel.split("/")}
        for rel, data in ordered
    ],
}
info_hash = hashlib.sha1(benc(info)).digest()
info_hash_holder["hash"] = info_hash
torrent = {
    "announce": f"udp://127.0.0.1:{udp_port}/announce",
    "announce-list": [[f"udp://127.0.0.1:{udp_port}/announce"],
                      [f"http://127.0.0.1:{http_port}/announce"]],
    "info": info,
}
torrent_path = os.path.join(WORK, "test.torrent")
with open(torrent_path, "wb") as f:
    f.write(benc(torrent))
print(f"torrent: pieces={piece_count} total={len(stream)} "
      f"infohash={info_hash.hex()} seeder=127.0.0.1:{seeder_port} "
      f"http_tracker={http_port} udp_tracker={udp_port}", flush=True)

# ---------- unit test ----------
extract_dir = os.path.join(WORK, "unzipped")
out = subprocess.run([HARNESS, "unit", torrent_path, zip_path, extract_dir],
                     capture_output=True, text=True, timeout=60)
print(out.stdout, flush=True)
assert out.returncode == 0, out.stderr
assert f"INFOHASH {info_hash.hex()}" in out.stdout, "infohash mismatch vs python"
assert "BENCODE_OK" in out.stdout and "UNIT_OK" in out.stdout
assert "PERCENT_OK" in out.stdout, "percent-encoding regression"
with zipfile.ZipFile(zip_path) as z:
    for name in z.namelist():
        with open(os.path.join(extract_dir, name), "rb") as f:
            assert f.read() == z.read(name), f"zip entry mismatch: {name}"
print("ZIP_VERIFY_OK", flush=True)

# ---------- download test ----------
data_dir = os.path.join(WORK, "download")
state_file = os.path.join(WORK, "state.json")
env = dict(os.environ, DHT_BOOTSTRAP=f"127.0.0.1:{dht_port}")
out = subprocess.run([HARNESS, "download", torrent_path, data_dir, state_file, "90"],
                     capture_output=True, text=True, timeout=120, env=env)
print(out.stdout, flush=True)
print(out.stderr, flush=True)
assert out.returncode == 0, "harness download failed"
assert "DOWNLOAD_COMPLETE" in out.stdout

for rel, data in files.items():
    path = os.path.join(data_dir, "TestBundle", rel)
    with open(path, "rb") as f:
        got = f.read()
    assert hashlib.sha1(got).hexdigest() == hashlib.sha1(data).hexdigest(), \
        f"file mismatch: {rel}"
    print(f"FILE_OK {rel} sha1={hashlib.sha1(got).hexdigest()}", flush=True)

print(f"http_hits={state['http_hits']} udp_hits={state['udp_hits']} "
      f"handshakes={state['handshakes']} requests_served={state['requests_served']} "
      f"seed_back_ok={state['seed_back_ok']}", flush=True)
assert state["http_hits"] >= 1, "HTTP tracker never hit"
assert state["udp_hits"] >= 1, "UDP tracker never hit"
assert state["requests_served"] > 0, "seeder served nothing"
assert state["seed_back_ok"], "engine did not serve a piece back (seeding)"
assert state["http_info_hash_ok"], "HTTP tracker got a corrupted info_hash"
assert state["udp_info_hash_ok"], "UDP tracker got a corrupted info_hash"
assert state["pex_handshake_ok"], "engine never sent BEP10/ut_pex handshake"
assert "PEX_RECEIVED" in out.stdout and "PEX_RECEIVED 0" not in out.stdout, \
    "engine did not process ut_pex added peers"
print("PEX_OK", flush=True)

# ---------- DHT-only download (no trackers at all) ----------
dht_torrent_path = os.path.join(WORK, "dht-only.torrent")
with open(dht_torrent_path, "wb") as f:
    f.write(benc({"info": info}))
dht_data_dir = os.path.join(WORK, "download-dht")
dht_state_file = os.path.join(WORK, "state-dht.json")
before_get_peers = state["dht_get_peers"]
out2 = subprocess.run([HARNESS, "download", dht_torrent_path, dht_data_dir,
                       dht_state_file, "90"],
                      capture_output=True, text=True, timeout=120, env=env)
print(out2.stdout, flush=True)
print(out2.stderr, flush=True)
assert out2.returncode == 0, "DHT-only download failed"
assert "DOWNLOAD_COMPLETE" in out2.stdout
for rel, data in files.items():
    path = os.path.join(dht_data_dir, "TestBundle", rel)
    with open(path, "rb") as f:
        assert hashlib.sha1(f.read()).hexdigest() == hashlib.sha1(data).hexdigest(), \
            f"DHT-only file mismatch: {rel}"
print(f"dht_get_peers={state['dht_get_peers']} "
      f"dht_announce_peer={state['dht_announce_peer']}", flush=True)
assert state["dht_get_peers"] > before_get_peers, "DHT get_peers never queried"
assert state["dht_announce_peer"] >= 1, "DHT announce_peer never sent"
print("DHT_OK", flush=True)
print("ALL_TESTS_OK", flush=True)
