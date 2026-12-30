"""Check the exact static directory uploaded to Cloudflare Pages."""

import argparse
import json
from html.parser import HTMLParser
from pathlib import Path
from urllib.parse import urljoin, urlsplit

from build import COMPONENTS, ROOT, TOOLS

ASSETS = {
    "images": ("assets/packages/imcodec_native/assets/web/imcodec_native.wasm", "notices/codecs.txt"),
    "pdf": (
        "pdfjs/pdf.min.mjs", "pdfjs/pdf.worker.min.mjs", "pdfjs/render.mjs", "notices/pdfjs.txt",
    ),
    "raw": ("assets/packages/rawkit/assets/web/rawkit_web.wasm", "notices/libraw.txt"),
}


class Links(HTMLParser):
    """Check all internal links and downloads using the generated HTML base."""

    def __init__(self, out: Path, base: str):
        super().__init__()
        self.out = out
        self.base = base
        self.found_base = False

    def handle_starttag(self, tag, attrs):
        attributes = dict(attrs)
        if tag == "base":
            self.found_base = attributes["href"] == self.base
            return
        for key in ("href", "src"):
            if key not in attributes:
                continue
            url = urlsplit(urljoin(self.base, attributes[key]))
            if url.scheme or url.netloc:
                continue
            if not url.path.startswith(self.base):
                raise ValueError(f"Link outside deployment path: {url.path}")
            path = self.out / url.path.removeprefix(self.base)
            if path.is_dir():
                path /= "index.html"
            if not path.is_file() or path.stat().st_size == 0:
                raise ValueError(f"Missing resource: {path}")


def check(tool: str, base: str):
    """Require all localized pages, runtime assets and local notices."""
    app = ROOT / "apps" / tool
    out = app / "build/web"
    catalogs = list((app / "lib/i18n").glob("*/site.i18n.json"))
    if tool == "booklet":
        guides = ("a3-to-a4", "a4-to-a5", "a5-to-a6", "letter-to-half-letter")
    else:
        guides = json.loads((app / "lib/i18n/en/site.i18n.json").read_text())["guides(map)"]
    pages = {
        out / ("" if p.parent.name == "en" else p.parent.name) / slug / "index.html"
        for p in catalogs
        for slug in ("", "notices", *guides)
    }
    if not pages or pages != set(out.rglob("index.html")):
        raise ValueError("Missing or stale localized pages")
    for page in pages:
        parser = Links(out, base)
        content = page.read_text()
        parser.feed(content)
        parser.close()
        if not parser.found_base or "[[" in content:
            raise ValueError(f"Invalid template or base URL in {page}")
    for asset in (
        "main.dart.js",
        f"{tool}_worker.js",
        "flutter_bootstrap.js",
        "shell.css",
        "start.js",
        "language.js",
        "notices/flutter.txt",
        *(asset for component in COMPONENTS[tool] for asset in ASSETS.get(component, ())),
        *(("example.pdf",) if tool == "booklet" else ()),
        "assets/packages/focale_tools/assets/fonts/JP.ttf",
        "assets/packages/focale_tools/assets/fonts/SC.ttf",
        "assets/packages/focale_tools/assets/fonts/TC.ttf",
    ):
        if (out / asset).stat().st_size == 0:
            raise ValueError(f"Empty asset: {asset}")
    if not any((out / "assets/fonts/fallback").rglob("*.woff2")):
        raise ValueError("Missing fallback fonts")
    files = [path for path in out.rglob("*") if path.is_file()]
    if len(files) > 20_000:
        raise ValueError(f"{tool} exceeds the Pages file count limit")
    for path in files:
        if path.stat().st_size > 25 * 1024**2:
            raise ValueError(f"Pages asset larger than 25 MiB: {path}")
    print(f"{tool}: verified {len(pages)} pages, local links and {len(files)} files.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("tool", nargs="?", choices=TOOLS)
    parser.add_argument("--base-path", default="")
    args = parser.parse_args()
    for name in (args.tool,) if args.tool else TOOLS:
        check(name, args.base_path + "/")
