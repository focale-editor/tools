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
from urllib.parse import unquote, urljoin, urlparse

ROOT = Path(__file__).resolve().parents[1]
SITE = ROOT / "packages/focale_site"
COMPONENTS = json.loads((SITE / "components.json").read_text())
TOOLS = tuple(COMPONENTS)
CONFIG = ROOT / ".dart_tool/package_config.json"


def run(*args, cwd=ROOT):
    """Stop at the first failed tool, including dependency resolution."""
    subprocess.run(args, cwd=cwd, check=True)


def package_config():
    """Locate the SDK and packages resolved for this build."""
    return json.loads(CONFIG.read_text())


def local_path(uri):
    """Convert a file URI from the package configuration."""
    path = unquote(urlparse(uri).path)
    return Path(path.lstrip("\\/") if os.name == "nt" else path)


def fallback_fonts(out, offline):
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
            target = out / "assets/fonts/fallback" / name
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(cache / name, target)


def installed_package(name):
    """Resolve both hosted packages and paths relative to the workspace config."""
    uri = next(p["rootUri"] for p in package_config()["packages"] if p["name"] == name)
    return local_path(urljoin(CONFIG.as_uri(), uri))


def codec_notices(out):
    """Bundle notices from the exact installed codec package."""
    codec = installed_package("imcodec_native")
    target = out / "notices"
    licenses = codec / "third_party/licenses"
    if not (licenses / "libheif/COPYING").exists():
        raise ValueError(f"Missing native codec licenses in {licenses}")
    with (target / "codecs.txt").open("w") as stream:
        for path in sorted(licenses.rglob("*")):
            if path.is_file():
                stream.write(f"\n=== {path.relative_to(licenses)} ===\n\n")
                stream.write(path.read_text(encoding="utf-8"))


def pdf_assets(out):
    """Serve the same PDF.js distribution, fonts, decoders and licenses in both tools."""
    source = ROOT / "node_modules/pdfjs-dist"
    viewer = out / "pdfjs"
    viewer.mkdir()
    for module in ("pdf.min.mjs", "pdf.worker.min.mjs"):
        shutil.copyfile(source / "build" / module, viewer / module)
    shutil.copyfile(SITE / "pdfjs/render.mjs", viewer / "render.mjs")
    with (out / "notices/pdfjs.txt").open("w", encoding="utf-8") as stream:
        stream.write((source / "LICENSE").read_text())
        for folder in ("cmaps", "iccs", "standard_fonts", "wasm"):
            shutil.copytree(source / folder, viewer / folder)
            for path in sorted((source / folder).glob("LICENSE*")):
                stream.write(f"\n=== {folder}/{path.name} ===\n\n")
                stream.write(path.read_text())


def build(tool, args):
    """Build one self-contained website with its own public origin."""
    app = ROOT / "apps" / tool
    out = app / "build/web"
    if out.exists():
        shutil.rmtree(out)
    # Flutter reads these two inputs from web/ before it runs its compiler.
    for name in ("index.html", "flutter_bootstrap.js"):
        shutil.copyfile(SITE / "templates" / name, app / "web" / name)
    run(
        "flutter", "build", "web", "--release", "--no-pub",
        "--no-web-resources-cdn", "--no-wasm-dry-run",
        f"--dart-define=FOCALE_EDITOR_ORIGIN={args.editor_origin}",
        cwd=app,
    )
    for asset in (SITE / "web").iterdir():
        if asset.is_dir():
            shutil.copytree(asset, out / asset.name)
        elif not (app / "web" / asset.name).exists():
            shutil.copyfile(asset, out / asset.name)
    worker = out / f"{tool}_worker.js"
    run(
        "dart", "compile", "js", "-O2", "--no-source-maps", "tool/worker.dart",
        "-o", worker, cwd=app,
    )
    for path in out.glob(worker.name + ".*"):
        path.unlink()
    run(
        "dart", "--disable-dart-dev", "tool/pages.dart",
        args.editor_origin, args.site_origin or f"https://{tool}.focale-editor.app",
        args.base_path, cwd=app,
    )
    fallback_fonts(out, args.offline)
    target = out / "notices"
    shutil.copyfile(ROOT / "LICENSE", target / "gpl-3.txt")
    shutil.copyfile(ROOT / "packages/focale_tools/LICENSE", target / "shared.txt")
    shutil.copyfile(out / "assets/NOTICES", target / "flutter.txt")
    if "images" in COMPONENTS[tool]:
        codec_notices(out)
    if "pdf" in COMPONENTS[tool]:
        pdf_assets(out)
    if tool == "booklet":
        run("dart", "--disable-dart-dev", "tool/example.dart", cwd=app)
    if "raw" in COMPONENTS[tool]:
        licenses = installed_package("rawkit") / "third_party/libraw"
        with (target / "libraw.txt").open("w", encoding="utf-8") as stream:
            for path in sorted(licenses.iterdir()):
                if path.is_file():
                    stream.write(path.read_text(encoding="utf-8") + "\n")


def main():
    """Resolve dependencies once and generate translations for the entire workspace."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("tool", nargs="?", choices=TOOLS)
    parser.add_argument("--offline", action="store_true", help="Use cached packages and fonts")
    parser.add_argument("--editor-origin", default="https://web.focale-editor.app")
    parser.add_argument("--site-origin", help="Public origin for alternate language links")
    parser.add_argument("--base-path", default="", help="Optional hosting prefix")
    parser.add_argument("--prepare-only", action="store_true", help="Stop after code generation")
    args = parser.parse_args()
    offline = ["--offline"] if args.offline else []
    run("flutter", "pub", "get", "--enforce-lockfile", *offline)
    run("npm", "ci", "--omit=optional", "--ignore-scripts", "--no-audit", "--no-fund", *offline)
    for folder in ("packages", "apps"):
        for catalog in sorted((ROOT / folder).glob("*/lib/i18n")):
            project = catalog.parents[1]
            shutil.copyfile(ROOT / "tool/slang.yaml", project / "slang.yaml")
            run("dart", "run", "slang", cwd=project)
    if not args.prepare_only:
        for tool in (args.tool,) if args.tool else TOOLS:
            build(tool, args)


if __name__ == "__main__":
    main()
