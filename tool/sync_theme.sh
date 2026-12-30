#!/usr/bin/env bash
# Optional refresh from a checkout of https://github.com/focale-editor/website.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
site=${1:?Usage: tool/sync_theme.sh /path/to/website}
theme="$site/packages/focale-web-theme"
if [[ ! -f "$theme/theme.scss" ]]; then
  echo "Expected packages/focale-web-theme in a focale-editor/website checkout." >&2
  exit 1
fi

sass=${SASS:-"$site/node_modules/.bin/sass"}
if [[ ! -x "$sass" ]]; then
  sass=sass
fi
"$sass" --no-source-map --no-error-css "$theme/theme.scss" "$root/packages/focale_site/web/brand/theme.css"
cp "$theme/LICENSE" "$root/packages/focale_site/web/notices/web-theme.txt"
cp "$site"/public/images/branding/{aperture,f,hero_background_dark}.svg "$root/packages/focale_site/web/brand/"
cp "$site/public/favicon.ico" "$root/packages/focale_site/web/"
