"""Build the static site, embedded Flutter app, worker and license notices."""

import argparse
import json
import os
import re
import shutil
import subprocess
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from urllib.parse import unquote, urlparse

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "build/web"


def run(*args):
    """Stop at the first failed tool, including dependency resolution."""
    subprocess.run(args, cwd=ROOT, check=True)


def package_config():
    """Locate the SDK and packages resolved for this build."""
    return json.loads(Path(".dart_tool/package_config.json").read_text())


def local_path(uri):
    """Convert a file URI from the package configuration."""
    path = unquote(urlparse(uri).path)
    return Path(path.lstrip("\\/") if os.name == "nt" else path)


def fallback_fonts(offline):
    """Host the engine's fallback fonts so file names never need a remote request.

    Browsers only fetch the few files that cover the characters on screen.
    """
    sdk = local_path(package_config()["flutterRoot"])
    source = (
        sdk
        / "bin/cache/flutter_web_sdk/lib/_engine/engine/font_fallback_data.dart"
    )
    names = set(
        re.findall(r"'([a-z0-9]+/v\d+/[\w-]+(?:\.\d+)?\.(?:woff2|ttf))'", source.read_text())
    )
    if not names:
        raise ValueError(f"No fallback fonts listed in {source}")
    cache = ROOT / "build/fallback_fonts"
    missing = [name for name in sorted(names) if not (cache / name).exists()]
    if missing and offline:
        print(f"Skipping {len(missing)} fallback fonts absent from {cache}.")
        missing = []

    def download(name):
        url = f"https://fonts.gstatic.com/s/{name}"
        for attempt in range(3):
            try:
                with urllib.request.urlopen(url, timeout=30) as response:
                    data = response.read()
                break
            except OSError:
                if attempt == 2:
                    raise
        target = cache / name
        target.parent.mkdir(parents=True, exist_ok=True)
        partial = target.with_name(target.name + ".part")
        partial.write_bytes(data)
        partial.replace(target)

    with ThreadPoolExecutor(8) as pool:
        list(pool.map(download, missing))
    for name in names:
        if (cache / name).exists():
            target = OUT / "assets/fonts/fallback" / name
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(cache / name, target)


def notices():
    """Serve the browser renderer and its fonts, decoders and licenses locally."""
    source = ROOT / "node_modules/pdfjs-dist"
    viewer = OUT / "pdfjs"
    viewer.mkdir()
    target = OUT / "notices"
    shutil.copyfile("LICENSE", target / "gpl-3.txt")
    shutil.copyfile(OUT / "assets/NOTICES", target / "flutter.txt")
    for module in ["pdf.min.mjs", "pdf.worker.min.mjs"]:
        shutil.copyfile(source / "build" / module, viewer / module)
    with (target / "pdfjs.txt").open("w", encoding="utf-8") as stream:
        stream.write((source / "LICENSE").read_text())
        for folder in ["cmaps", "iccs", "standard_fonts", "wasm"]:
            shutil.copytree(source / folder, viewer / folder)
            for path in sorted((source / folder).glob("LICENSE*")):
                stream.write(f"\n=== {folder}/{path.name} ===\n\n")
                stream.write(path.read_text())


def main():
    """Use one release recipe for local previews and static hosting."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--offline", action="store_true", help="Use the local Pub cache"
    )
    parser.add_argument("--editor-origin", default="https://web.focale-editor.app")
    parser.add_argument(
        "--site-origin",
        default="https://booklet.focale-editor.app",
        help="Public origin used in alternate language links",
    )
    parser.add_argument(
        "--base-path", default="", help="Repository path from GitHub Pages"
    )
    args = parser.parse_args()
    os.chdir(ROOT)
    run(
        "flutter",
        "pub",
        "get",
        "--enforce-lockfile",
        *(["--offline"] if args.offline else []),
    )
    run(
        "npm",
        "ci",
        "--omit=optional",
        "--ignore-scripts",
        "--no-audit",
        "--no-fund",
        *(["--offline"] if args.offline else []),
    )
    run("dart", "run", "slang")
    # Drop obsolete language and preset paths before rebuilding.
    if OUT.exists():
        shutil.rmtree(OUT)
    run(
        "flutter",
        "build",
        "web",
        "--release",
        "--no-pub",
        "--no-web-resources-cdn",
        "--no-wasm-dry-run",
    )
    run(
        "dart",
        "compile",
        "js",
        "-O2",
        "--no-source-maps",
        "tool/worker.dart",
        "-o",
        str(OUT / "booklet_worker.js"),
    )
    run("dart", "run", "tool/example.dart")
    run(
        "dart",
        "--disable-dart-dev",
        "tool/pages.dart",
        args.editor_origin,
        args.site_origin,
        args.base_path,
    )
    for path in OUT.glob("booklet_worker.js.*"):
        path.unlink()
    fallback_fonts(args.offline)
    notices()


if __name__ == "__main__":
    main()
