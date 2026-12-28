#!/usr/bin/env python3
"""联网调试用的小服务器：只把一份样式文件给键盘读，不接收任何内容。
用法：python3 scripts/style-server.py [样式文件] [端口]    按 Ctrl-C 停止
"""
import pathlib
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

FILE = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else pathlib.Path(__file__).with_name("style.yaml"))
PORT = int(sys.argv[2]) if len(sys.argv) > 2 else 47865


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path != "/style.yaml":
            return self.send_error(404)
        body = FILE.read_bytes()
        self.send_response(200)
        self.send_header("Content-Type", "text/yaml; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


print(f"样式文件 {FILE}，端口 {PORT}", flush=True)
ThreadingHTTPServer(("0.0.0.0", PORT), Handler).serve_forever()
