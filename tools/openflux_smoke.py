"""Local OpenFlux exit/client smoke test for packaged Windows/Linux binaries.

Usage: python tools/openflux_smoke.py path/to/openflux[.exe]
"""

import http.server
import pathlib
import socket
import subprocess
import sys
import tempfile
import threading
import time


def free_port():
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        return sock.getsockname()[1]


class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(204)
        self.end_headers()

    def log_message(self, *args):
        pass


def wait_port(port, proc):
    for _ in range(80):
        if proc.poll() is not None:
            raise RuntimeError(f"OpenFlux exited: {proc.returncode}")
        try:
            with socket.create_connection(("127.0.0.1", port), timeout=0.1):
                return
        except OSError:
            time.sleep(0.1)
    raise TimeoutError(f"port {port} did not open")


def socks_get(port, target):
    host, web_port = target
    with socket.create_connection(("127.0.0.1", port), timeout=6) as conn:
        conn.settimeout(10)
        conn.sendall(b"\x05\x01\x00")
        if conn.recv(2) != b"\x05\x00":
            raise RuntimeError("SOCKS greeting failed")
        raw_host = host.encode("ascii")
        conn.sendall(b"\x05\x01\x00\x03" + bytes([len(raw_host)]) + raw_host + web_port.to_bytes(2, "big"))
        reply = conn.recv(10)
        if len(reply) < 2 or reply[1] != 0:
            raise RuntimeError(f"SOCKS connect failed: {reply!r}")
        conn.sendall(f"GET /generate_204 HTTP/1.1\r\nHost: {host}\r\nConnection: close\r\n\r\n".encode())
        response = conn.recv(256)
        if b" 204 " not in response.split(b"\r\n", 1)[0]:
            raise RuntimeError(f"unexpected response: {response[:100]!r}")


def main(binary):
    exit_port, socks_port, web_port = free_port(), free_port(), free_port()
    target_host = socket.gethostbyname(socket.gethostname())
    server = http.server.ThreadingHTTPServer(("0.0.0.0", web_port), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    with tempfile.TemporaryDirectory(prefix="thujia-openflux-smoke-") as temp:
        root = pathlib.Path(temp)
        key = root / "secret.txt"
        key.write_text("0123456789abcdef0123456789abcdef", encoding="utf-8")
        config = root / "client.conf"
        config.write_text(
            "[Interface]\nRole = client\nInbound = socks5\nCodec = batched\n"
            f"Socks5 = 127.0.0.1:{socks_port}\nEncryptionKeyFile = {key}\n"
            "URL = http://openflux\nSessionContext = http://openflux\n\n"
            f"[Transport \"direct\"]\nType = direct\nPriority = 100\nDial = 127.0.0.1:{exit_port}\n",
            encoding="utf-8",
        )
        common = ["--transport", "direct", "--negotiate", "--codec", "batched",
                  "--encryption-key-file", str(key), "--session-context", "http://openflux"]
        exit_proc = subprocess.Popen([binary, "--role", "exit", "--mode", "l4",
                                      "--direct-listen", f"127.0.0.1:{exit_port}", *common],
                                     stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        client_proc = None
        try:
            wait_port(exit_port, exit_proc)
            client_proc = subprocess.Popen([binary, "--config", str(config),
                                            "--role", "client", "--inbound", "socks5",
                                            "--negotiate", "--codec", "batched",
                                            "--socks5", f"127.0.0.1:{socks_port}",
                                            "--encryption-key-file", str(key),
                                            "--session-context", "http://openflux"],
                                           stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
            wait_port(socks_port, client_proc)
            socks_get(socks_port, (target_host, web_port))
            print("OpenFlux SOCKS -> local exit -> HTTP 204: OK")
        except Exception:
            for name, proc in (("client", client_proc), ("exit", exit_proc)):
                if proc is not None and proc.stdout is not None:
                    proc.terminate()
                    try:
                        data, _ = proc.communicate(timeout=3)
                        print(f"{name} log:\n{data.decode(errors='replace')[-4000:]}", file=sys.stderr)
                    except subprocess.TimeoutExpired:
                        pass
            raise
        finally:
            for proc in (client_proc, exit_proc):
                if proc is None:
                    continue
                proc.terminate()
                try:
                    proc.wait(timeout=3)
                except subprocess.TimeoutExpired:
                    proc.kill()
                    proc.wait(timeout=3)
                if proc.stdout:
                    proc.stdout.close()
            server.shutdown()


if __name__ == "__main__":
    main(str(pathlib.Path(sys.argv[1]).resolve()))
