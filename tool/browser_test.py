"""Run Playwright against each selected release build on a private local port."""

import argparse
import os
import subprocess
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from threading import Thread

from build import ROOT, TOOLS


class SiteHandler(SimpleHTTPRequestHandler):
    """Keep normal asset requests out of CI logs."""

    def log_request(self, code, size="-"):
        if int(code) >= 400:
            super().log_request(code, size)


def test(tool):
    """Serve the exact files to be published and always close the server."""
    app = ROOT / "apps" / tool
    handler = partial(SiteHandler, directory=app / "build/web")
    with ThreadingHTTPServer(("127.0.0.1", 0), handler) as server:
        thread = Thread(target=server.serve_forever)
        thread.start()
        try:
            origin = f"http://127.0.0.1:{server.server_port}"
            subprocess.run(
                ["node", "tool/browser_test.cjs"], cwd=app, check=True,
                env={**os.environ, f"{tool.upper()}_ORIGIN": origin},
            )
        finally:
            server.shutdown()
            thread.join()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("tool", nargs="?", choices=TOOLS)
    args = parser.parse_args()
    for name in (args.tool,) if args.tool else TOOLS:
        test(name)
