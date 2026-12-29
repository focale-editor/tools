"""Refresh the shared Focale Convert shell from a local checkout."""

import shutil
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
UPSTREAM = Path(sys.argv[1])


def sync(path, target=None):
    """Preserve upstream files, changing only application-specific identifiers."""
    source = UPSTREAM / path
    destination = ROOT / (target or path)
    destination.parent.mkdir(exist_ok=True, parents=True)
    if source.is_dir():
        shutil.copytree(source, destination, dirs_exist_ok=True)
    elif source.suffix in {".js", ".css", ".py", ".dart"}:
        text = source.read_text().replace("Convert ", "Booklet ")
        text = text.replace("convertHost", "bookletHost").replace("focale-convert.", "focale-booklet.")
        destination.write_text(text)
    else:
        shutil.copy2(source, destination)


for item in (
    ".github/assets/focale.png", "tool/subset_fonts.py", "tool/sync_theme.sh",
    "web/brand", "web/favicon.ico", "web/notices", "web/notices.css",
    "web/language.js", "web/start.js", "web/flutter_bootstrap.js",
    "lib/design/theme/app_theme.dart", "lib/shared/button_label.dart", "lib/shared/LICENSE",
):
    sync(item)
sync("web/convert.css", "web/shell.css")
