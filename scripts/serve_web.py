#!/usr/bin/env python3
"""Minimal static server for Flutter Web with proper WASM MIME type and SPA fallback."""
from __future__ import annotations

import functools
import http.server
import os
import sys
from pathlib import Path


class FlutterWebHandler(http.server.SimpleHTTPRequestHandler):
    extensions_map = {
        **http.server.SimpleHTTPRequestHandler.extensions_map,
        ".wasm": "application/wasm",
        ".js": "application/javascript",
        ".mjs": "application/javascript",
        ".json": "application/json",
    }

    def end_headers(self) -> None:
        self.send_header("Cache-Control", "no-cache")
        super().end_headers()

    def do_GET(self) -> None:
        path = self.translate_path(self.path)
        if not os.path.exists(path) and "." not in os.path.basename(self.path.split("?")[0]):
            self.path = "/index.html"
        super().do_GET()


def main() -> None:
    root = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else Path("apps/mobile/build/web").resolve()
    port = int(sys.argv[2]) if len(sys.argv) > 2 else 8088
    host = sys.argv[3] if len(sys.argv) > 3 else "127.0.0.1"
    handler = functools.partial(FlutterWebHandler, directory=str(root))
    http.server.ThreadingHTTPServer.allow_reuse_address = True
    server = http.server.ThreadingHTTPServer((host, port), handler)
    print(f"Serving {root} at http://{host}:{server.server_port}", flush=True)
    server.serve_forever()


if __name__ == "__main__":
    main()
