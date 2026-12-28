from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import urllib.request

LOG = "/Users/thiagoams/Documents/SwfitUit-projects/QuickSet/.cursor/debug-07c303.log"
DEST = "http://127.0.0.1:7312/ingest/f1b6e856-c71d-486d-acf9-71412521d8a6"


class Handler(BaseHTTPRequestHandler):
    def do_POST(self):
        length = int(self.headers.get("Content-Length", "0"))
        body = self.rfile.read(length)
        request = urllib.request.Request(
            DEST,
            data=body,
            headers={"Content-Type": "application/json", "X-Debug-Session-Id": "07c303"},
            method="POST",
        )
        try:
            urllib.request.urlopen(request, timeout=2).read()
        except Exception:
            with open(LOG, "a", encoding="utf-8") as handle:
                handle.write(body.decode("utf-8", "replace").rstrip() + "\n")
        self.send_response(204)
        self.end_headers()

    def log_message(self, fmt, *args):
        return


ThreadingHTTPServer(("0.0.0.0", 7313), Handler).serve_forever()
