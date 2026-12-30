"""Serve private local fixtures over TLS and check exact TS packet publication."""
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
import ssl
import subprocess
import sys
import tempfile
import threading


data = (b"\x47\x01\x02\x10" + b"\0" * 184) * 222


class Stream(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def do_GET(self):
        assert not self.headers.get("Authorization")
        self.send_response(302 if self.path == "/redirect" else 200)
        payload = data
        if self.path == "/bad":
            payload = data[:1880] + b"\0" * 188
        if self.path == "/partial":
            payload = data[:-1]
        if self.path == "/redirect":
            self.send_header("Location", "/normal")
        if self.path == "/chunked":
            self.send_header("Transfer-Encoding", "chunked")
            self.end_headers()
            for i in range(0, len(payload), 977):
                block = payload[i:i + 977]
                self.wfile.write(f"{len(block):x}\r\n".encode() + block + b"\r\n")
            self.wfile.write(b"0\r\n\r\n")
        else:
            self.send_header("Content-Length", str(len(payload)))
            self.end_headers()
            self.wfile.write(payload)


def main():
    binary = Path(sys.argv[1]).resolve()
    with tempfile.TemporaryDirectory() as tmp, HTTPServer(("127.0.0.1", 0), Stream) as server:
        directory = Path(tmp)
        subprocess.run(["openssl", "req", "-newkey", "rsa:2048", "-nodes", "-x509", "-days", "1",
                        "-subj", "/CN=localhost", "-addext", "subjectAltName=DNS:localhost",
                        "-keyout", "key.pem", "-out", "cert.pem"], cwd=directory, check=True, stderr=subprocess.PIPE)
        context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        context.load_cert_chain(directory / "cert.pem", directory / "key.pem")
        server.socket = context.wrap_socket(server.socket, server_side=True)
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            for mode in ("normal", "chunked", "redirect", "bad", "partial", "mismatch"):
                host = "127.0.0.1" if mode == "mismatch" else "localhost"
                output = directory / (mode + ".ts")
                subprocess.run([binary, f"{host}:{server.server_port}", "/" + mode, output],
                               cwd=directory, timeout=12, check=True)
                assert not Path(str(output) + ".part").exists()
                if mode in ("normal", "chunked"):
                    assert output.read_bytes() == data
                else:
                    assert not output.exists(), mode
        finally:
            server.shutdown()
            thread.join()
        print("Local recording TLS, chunked and fixed TS, invalid body, redirect and cleanup passed")


if __name__ == "__main__":
    main()
