"""Loopback-only checkout lab. Requires Python 3.9+ and Swift 6."""
import argparse
import contextlib
import http.client
import json
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
import sqlite3
import subprocess
import tempfile
import threading
from uuid import UUID


class Orders(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def reply(self, status, body):
        data = json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def disconnect(self, phase):
        print(f"  server | connection lost {phase} commit", flush=True)
        self.close_connection = True  # No HTTP response.

    def do_GET(self):
        self.process(False)

    def do_POST(self):
        self.process(True)

    def process(self, write):
        fault = self.headers.get("X-Demo-Fault")
        if fault == "unavailable":
            return self.reply(503, {})
        if not self.path.startswith("/orders/"):
            return self.reply(404, {})
        try:
            key = self.path.split("/orders/", 1)[1]
            if str(UUID(key)).upper() != key:
                raise ValueError()
            if write:
                size = int(self.headers.get("Content-Length", 0))
                if not 1 <= size <= 2048:
                    raise ValueError()
                body = json.loads(self.rfile.read(size))
                if not isinstance(body, dict) or body.get("id") != key:
                    raise ValueError()
                sku = body.get("sku")
                if not isinstance(sku, str) or not sku:
                    raise ValueError()
        except (TypeError, ValueError):
            return self.reply(400, {})
        if write and fault == "before":
            return self.disconnect("before")
        with contextlib.closing(sqlite3.connect(self.server.db)) as db, db:
            created = False
            if write:
                created = db.execute("INSERT OR IGNORE INTO orders VALUES (?, ?)",
                                     (key, sku)).rowcount == 1
            row = db.execute("SELECT sku FROM orders WHERE id = ?", (key,)).fetchone()
        if row is None:
            return self.reply(404, {})
        if write and row[0] != sku:
            return self.reply(409, {})
        if write and fault == "after":
            return self.disconnect("after")
        self.reply(201 if created else 200, {"id": key, "sku": row[0]})


def server(db_path, port=0):
    with contextlib.closing(sqlite3.connect(db_path)) as db, db:
        db.execute("CREATE TABLE IF NOT EXISTS orders (id TEXT PRIMARY KEY, sku TEXT NOT NULL)")
    httpd = HTTPServer(("127.0.0.1", port), Orders)
    httpd.db = db_path
    return httpd


def require(ok, reason):
    if not ok:
        raise RuntimeError(reason)


def run(client, directory, phase):
    journal = directory / "order.json"
    with server(directory / "orders.sqlite3") as httpd:
        port = httpd.server_port
        thread = threading.Thread(target=httpd.serve_forever, daemon=True)
        thread.start()

        def count():
            with contextlib.closing(sqlite3.connect(httpd.db)) as db:
                return db.execute("SELECT COUNT(*) FROM orders").fetchone()[0]

        def call(command, fault, expected, total):
            result = subprocess.check_output([client, str(port), journal, command, fault],
                                             timeout=12, text=True).strip()
            key, state = result.split()
            require(key == json.loads(journal.read_text())["id"], "journal mismatch")
            require(state == expected, f"expected {expected}, received {state}")
            rows = count()
            require(rows == total, f"expected {total} orders, found {rows}")
            print(f"  client | {command:5}  {state:9} | ledger: {rows}")
            return key

        try:
            print(f"\nLost connection {phase} commit")
            initial = int(phase == "after")
            key = call("send", phase, "unknown", initial)
            # Each invocation starts a brand new Swift process.
            for command, fault, outcome, total in [
                ("check", "unavailable", "unknown", initial),
                ("check", "none", "confirmed" if initial else "absent", initial),
                ("retry", "none", "confirmed", 1),
                ("retry", "none", "confirmed", 1)
            ]:
                require(call(command, fault, outcome, total) == key, "operation ID changed")
            conn = http.client.HTTPConnection("127.0.0.1", port, timeout=4)
            conn.request("POST", "/orders/" + key, json.dumps({"id": key, "sku": "OTHER"}))
            resp = conn.getresponse()
            resp.read()
            conn.close()
            require(resp.status == 409 and count() == 1, "payload conflict missed")
            print("  server | same ID, changed item → 409 | ledger: 1")
        finally:
            httpd.shutdown()
            thread.join()


if __name__ == "__main__":
    args = argparse.ArgumentParser(description=__doc__)
    args.add_argument("--serve", action="store_true", help="Serve the optional SwiftUI demo.")
    if args.parse_args().serve:
        with server("orders.sqlite3", 8765) as api:
            print("Serving the SwiftUI demo on http://127.0.0.1:8765")
            api.serve_forever()
    else:
        root = Path(__file__).resolve().parent
        subprocess.run(["swift", "build", "--product", "order-client"], cwd=root, check=True)
        binary = subprocess.check_output(["swift", "build", "--show-bin-path"], cwd=root, text=True)
        for failure in ("before", "after"):
            with tempfile.TemporaryDirectory() as folder:
                run(Path(binary.strip()) / "order-client", Path(folder), failure)
        print("\nPASS · Both recoveries ended with exactly one order.")
