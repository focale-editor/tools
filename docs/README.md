# Maintainer guide

See [architecture decisions](adr/README.md).

## Pages and languages

English pages use the deployment root. Other languages are prefixed with
the Slang language tag. Only the homepage redirects on language detection.
Explicit conversion and notices URLs retain their language. The site and Flutter use the same locale and format declarations.

- Edit the HTML in `web/index.html`. The build renders this Mustache template
  into `build/web` and passes the language and format to Flutter through
  `lang` and `data-format`. The [notices partial](../tool/notices.html)
  uses the same shell. Link to tracked licenses on GitHub and serve the
  generated Flutter and codec notices locally. Keep a copy of the licenses
  in the distribution. Generated HTML stays outside the source tree.
- Edit `site.i18n.json` for website text and `converter.i18n.json` for Flutter
  in `lib/i18n/<locale>`. To add a locale, translate both files in a new
  language directory. Use its own name for `name`. Slang supplies the locale
  list, the language links and the matching alternate URLs.
- To feature a conversion, add its description under the same key in
  `guides(map)` in each language. For example, `heic-to-jpg` presets JPEG.
  Base-locale order determines the links. Keys must use canonical extensions
  from `lib/conversion/formats.dart`. The build rejects unknown conversions.
- Rebuild after adding or removing a page. Run `flutter test` to check the
  generated links, presets, translations and conversion behaviour.

## Regional fonts

The three bundled subsets cover the Japanese and Chinese interface text.
To add characters after a translation change, use fontTools 4.69.1 and
Noto Sans CJK 2.004 from the variable TrueType collection.

```sh
python3 tool/subset_fonts.py /path/to/NotoSansCJK-VF.ttc
```

Check the output for all three scripts. Keep the OFL notice in
`web/notices/noto-cjk.txt` alongside the other font notices.
The ordinary Pages build reads the committed fonts and requires no font tools.

## Shared code

- Edit the contour algorithm and flexible button label in `lib/shared`. Run
  `python3 tool/sync_editor.py ../Focale` to refresh the editor snapshots and
  add `--check` to verify them. The editor keeps its geometry and memory policies.
- The [Sass theme](https://github.com/focale-editor/website/tree/main/packages/focale-web-theme)
  lives in `packages/focale-web-theme` in the website repository. Check out
  the desired revision and run `tool/sync_theme.sh /path/to/website` to refresh
  the compiled CSS, license and artwork. The script uses Dart Sass from the
  website checkout or from PATH. The theme has no npm dependency. Keep the
  font notices in sync when replacing the separately bundled WOFF2 files.
  Normal builds require neither sibling checkout.
- ImcodecNative is pinned because its asynchronous encoder backend is internal
  in 0.2.12. Check the worker interface, source tag in the notices and browser
  tests together on updates. The build obtains codec license files from the
  installed package. The corresponding release includes the source archives
  and instructions for rebuilding the replaceable Wasm module.

## Publication checklist

Build from a clean checkout and verify that the deployed revision is
publicly accessible on [GitHub](https://github.com/focale-editor/convert).
Keep private assets, credentials, photographs and local test output outside
the source directories. Verify the editor's receiving origin before enabling
handoff on a new domain.
