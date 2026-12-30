# focale_site

The static HTML renderer and browser assets for Focale Tools. Each app passes
its Slang locales, presets and file types to `toolPages` from its own directory.
`components.json` selects its optional assets and notices. The shared templates render navigation, local file
selection, language links and notices. Flutter starts on demand.
The [PDF renderer](pdfjs/render.mjs) is only installed with PDF.js.

[Workspace guide](../../CONTRIBUTING.md) · [MIT](LICENSE) · [Third-party notices](web/notices)
