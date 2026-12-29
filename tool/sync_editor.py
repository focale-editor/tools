"""Install or verify the editor's MIT source snapshots from Focale Convert."""

from argparse import ArgumentParser
from pathlib import Path

shared = Path(__file__).resolve().parents[1] / "lib/shared"
parser = ArgumentParser(description=__doc__)
parser.add_argument("editor", type=Path)
parser.add_argument("--check", action="store_true")
args = parser.parse_args()
raster = args.editor / "lib/engine/raster"
buttons = args.editor / "lib/design/widgets/buttons"
if not (raster / "pixel_outline.dart").exists():
    parser.error("Expected the Focale checkout")

if (args.editor / "lib/core/bytes/unsigned_int32.dart").read_bytes() != (
    shared / "unsigned_int32.dart"
).read_bytes():
    parser.error("Unsigned multiplication differs between projects")


def snapshot(name: str) -> str:
    """Keep provenance explicit and use the editor's existing byte helper."""
    source = (
        (shared / name)
        .read_text()
        .replace(
            "'unsigned_int32.dart'", "'package:focale/core/bytes/unsigned_int32.dart'"
        )
    )
    return (
        f"// Generated from FocaleConvert/lib/shared/{name}. Do not edit.\n"
        "// SPDX-License-Identifier: MIT\n" + source
    )


license_text = (shared / "LICENSE").read_text()
files = {
    buttons / "button_label.dart": snapshot("button_label.dart"),
    buttons / "button_label.LICENSE": license_text,
    raster / "pixel_outline.vendor.dart": snapshot("pixel_outline.dart"),
    raster / "pixel_outline.LICENSE": license_text,
}
for path, value in files.items():
    if args.check:
        if not path.exists() or path.read_text() != value:
            parser.error(f"Stale snapshot at {path}")
    else:
        path.write_text(value)
