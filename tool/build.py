"""Build the static site, embedded Flutter app, worker and license notices."""

import argparse
import json
import os
import shutil
import subprocess
from pathlib import Path
from urllib.parse import unquote, urlparse

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "build/web"


def run(*args):
    """Stop at the first failed tool, including dependency resolution."""
    subprocess.run(args, cwd=ROOT, check=True)


def notices():
    """Bundle notices from the exact installed codec package."""
    packages = json.loads(Path(".dart_tool/package_config.json").read_text())[
        "packages"
    ]
    uri = next(p["rootUri"] for p in packages if p["name"] == "imcodec_native")
    codec = Path(unquote(urlparse(uri).path))
    if os.name == "nt":
        codec = Path(str(codec).lstrip("\\/"))
    target = OUT / "notices"
    shutil.copyfile("LICENSE", target / "gpl-3.txt")
    shutil.copyfile(OUT / "assets/NOTICES", target / "flutter.txt")
    licenses = codec / "third_party/licenses"
    if not (licenses / "libheif/COPYING").exists():
        raise ValueError(f"Missing native codec licenses in {licenses}")
    with (target / "codecs.txt").open("w") as stream:
        for path in sorted(licenses.rglob("*")):
            if path.is_file():
                stream.write(f"\n=== {path.relative_to(licenses)} ===\n\n")
                stream.write(path.read_text(encoding="utf-8"))
    shutil.copyfile("lib/shared/LICENSE", target / "shared.txt")


def main():
    """Use one release recipe for local previews and static hosting."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--offline", action="store_true", help="Use the local Pub cache"
    )
    parser.add_argument("--editor-origin", default="https://web.focale-editor.app")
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
    run("dart", "run", "slang")
    # Drop obsolete language and guide paths before rebuilding.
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
        f"--dart-define=FOCALE_EDITOR_ORIGIN={args.editor_origin}",
    )
    run(
        "dart",
        "compile",
        "js",
        "-O2",
        "--no-source-maps",
        "tool/worker.dart",
        "-o",
        str(OUT / "convert_worker.js"),
    )
    # This pure Dart renderer needs no host-native codec build hooks.
    run(
        "dart",
        "--disable-dart-dev",
        "tool/pages.dart",
        args.editor_origin,
        args.base_path,
    )
    for path in OUT.glob("convert_worker.js.*"):
        path.unlink()
    notices()


if __name__ == "__main__":
    main()
