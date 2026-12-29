"""Check the exact static directory uploaded to GitHub Pages."""

import argparse
import json
from html.parser import HTMLParser
from pathlib import Path
from urllib.parse import urljoin, urlsplit

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "build/web"


class Links(HTMLParser):
    """Check all internal links and downloads using the generated HTML base."""

    def __init__(self, base: str):
        super().__init__()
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
            path = OUT / url.path.removeprefix(self.base)
            if path.is_dir():
                path /= "index.html"
            if not path.is_file() or path.stat().st_size == 0:
                raise ValueError(f"Missing resource: {path}")


def check(base: str):
    """Require all localized pages, runtime assets and local notices."""
    catalogs = list((ROOT / "lib/i18n").glob("*/site.i18n.json"))
    guides = json.loads((ROOT / "lib/i18n/en/site.i18n.json").read_text())[
        "guides(map)"
    ]
    pages = {
        OUT / ("" if p.parent.name == "en" else p.parent.name) / slug / "index.html"
        for p in catalogs
        for slug in ("", "notices", *guides)
    }
    if not pages or pages != set(OUT.rglob("index.html")):
        raise ValueError("Missing or stale localized pages")
    for page in pages:
        parser = Links(base)
        content = page.read_text()
        parser.feed(content)
        parser.close()
        if not parser.found_base or "[[" in content:
            raise ValueError(f"Invalid template or base URL in {page}")
    for asset in (
        "main.dart.js",
        "convert_worker.js",
        "pdfjs/pdf.mjs",
        "pdfjs/pdf.worker.mjs",
        "document.mjs",
        "assets/packages/rawkit/assets/web/rawkit_web.wasm",
        "notices/pdfjs.txt",
        "notices/libraw.txt",
        "flutter_bootstrap.js",
        "assets/packages/imcodec_native/assets/web/imcodec_native.wasm",
        "assets/assets/fonts/JP.ttf",
        "assets/assets/fonts/SC.ttf",
        "assets/assets/fonts/TC.ttf",
    ):
        if (OUT / asset).stat().st_size == 0:
            raise ValueError(f"Empty asset: {asset}")
    if not any((OUT / "assets/fonts/fallback").rglob("*.woff2")):
        raise ValueError("Missing fallback fonts")
    print(f"Verified {len(pages)} pages, local links and runtime assets.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--base-path", default="")
    check(parser.parse_args().base_path + "/")
