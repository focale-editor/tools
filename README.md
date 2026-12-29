<p align="center">
  <a href="https://focale-editor.github.io/booklet/">
    <img src=".github/assets/focale.png" alt="Focale logo" width="112" height="112">
  </a>
</p>

<h1 align="center">Focale Booklet</h1>

<p align="center">
  Turn PDFs into printable booklets and mini-zines in your browser.
</p>

<p align="center">
  <a href="https://github.com/focale-editor/booklet/actions/workflows/deploy.yml"><img src="https://img.shields.io/github/actions/workflow/status/focale-editor/booklet/deploy.yml?branch=main&style=flat-square&label=build" alt="Build status"></a>
  <a href="pubspec.yaml"><img src="https://img.shields.io/badge/built_with-Flutter-02569B?style=flat-square&logo=flutter&logoColor=white" alt="Built with Flutter"></a>
  <a href="#privacy"><img src="https://img.shields.io/badge/processing-on_device-354056?style=flat-square" alt="Processing: on device"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-GPL--3.0--only-538BD5?style=flat-square" alt="License: GPL-3.0-only"></a>
</p>

<p align="center">
  <a href="https://focale-editor.github.io/booklet/"><strong>Open Focale Booklet</strong></a> ·
  <a href="https://focale-editor.app">Focale</a> ·
  <a href="https://github.com/focale-editor/community">Community & support</a> ·
  <a href="CONTRIBUTING.md">Contributing</a>
</p>

![The front and back covers of an eight-page travel booklet on an A4 sheet, with fold and print settings.](.github/assets/booklet.webp)

## What you can do

- **Prepare your pages.** Choose, drop or paste PDFs, or try the illustrated
  example. In **Pages**, move files up or down, inspect the thumbnails and
  choose the pages to keep. Leave the field empty to include the whole file.
  A selection of `1-4, +2, 7` places two blanks between pages 4 and 7.
  Pages can also be repeated or listed out of order.
- **Check the result.** **Sheets** shows both sides in print order.
  **Read** shows the finished book from cover to cover. Downloads always use
  print order. The page labels refer to the assembled book.
- **Choose a format.** Use A3 through A10, Letter, Legal, Tabloid or a custom
  sheet. Print two, four or eight pages per side, or fold a single-sided mini-zine.
- **Make a longer book.** Divide the stack into smaller groups of folded sheets
  called signatures. Optionally balance their sizes or save a ZIP with one PDF
  per signature (two per signature for manual duplex).
- **Fine-tune the print.** Advanced options include right binding, fold and
  stitching marks, page numbers, inside margins, scale, rotation and offsets.
  To compensate for creep, enter the paper thickness in micrometres. For example,
  100 moves the artwork 0.1 mm towards the spine for each level of nesting.
- **Use your language.** English, French, German, Spanish, Italian, Japanese,
  Polish, Brazilian Portuguese, Russian, and Simplified and Traditional Chinese
  are available.

## Printing your first booklet

For the default two pages per side, follow these steps.

1. Choose the size of the **paper in your printer**. An A4 sheet folds to roughly A5.
2. Select **Test sheet** to check your printer without using any of your pages.
   Print at actual size, one PDF page per side, with the printer's booklet mode off.
3. For automatic duplex, flip on the **short edge**. For manual duplex, print the
   fronts first, then reload the same sheets to print on the other side. Reverse the
   order of the backs if your printer takes the last sheet first.
4. Fold the test with page 1 on the cover. If pages 2 and 3 are upside down, change
   the flip edge or rotate the manual backs by 180°. Return to your document and
   download it with those settings.
5. Put each signature's first sheet on the outside and nest the following sheets
   inside it. Fold each group separately and stack the groups in order.

Each double-sided sheet holds four pages. For example, an eight-page left-bound
booklet uses the following order.

| Sheet | Front (left, right) | Back (left, right) |
| --- | --- | --- |
| Outer | 8, 1 | 2, 7 |
| Inner | 6, 3 | 4, 5 |

## Printing smaller formats

Use actual size and one PDF page per printed side. Each strip you cut out folds
into four book pages. The folding menu shows the maximum page count per signature.

| Layout | Print | After printing |
| --- | --- | --- |
| 4 pages per side | Portrait, long-edge duplex | Cut horizontally across the middle. Stack the top strip over the bottom one. |
| 8 pages per side | Landscape, short-edge duplex | Cut into quarters. Take the top row from left to right, then the bottom row in the same order. |

Keep the strips in sheet order and nest them within each signature before folding.
A ZIP starts each signature on fresh paper. An ordinary PDF can fit strips from
different signatures on one sheet.

For a **mini-zine**, print one side only. Each sheet makes a separate eight-page
book. Crease the four columns and two rows. Slit only the middle half of the long
centre crease. Fold lengthwise, push the ends together to open the slit into a
diamond, then flatten the panels with page 1 on the front. Enable fold marks to
show the slit as a dashed line.

## PDF support

- Open up to 20 unencrypted PDFs totalling 64 MiB and 1,000 pages. The assembled
  selection is also limited to 1,000 pages before automatic padding. Damaged files,
  unsupported content or browser memory limits can prevent processing. The PDFs
  inside a ZIP are limited to a combined 128 MiB.
- Blank pages are added at the end when needed. Inserted blanks count towards
  page numbers but remain unprinted.
- The output keeps original page drawing instructions, text, embedded fonts,
  images and vector paths. Each page is clipped to its visible area. When merging
  multiple files, document-wide colour profiles and layer visibility settings
  are omitted. Check the preview before printing layered artwork.
- For a single input, exports keep the title, authors, subject, keywords and
  rights information from PDF properties and supported XMP fields. Focale Booklet
  updates the generation details. Merged books omit source document metadata
  to avoid attributing the entire book to one file.
- Annotations and form fields are omitted. Flatten them before importing if they
  must appear in print. The new document does not retain bookmarks, interactive
  links or digital signatures. Keep your original.
- Custom sizes and margins use whole millimetres. Sheet edges range from 50 to
  1,000 mm. Scale is relative to the fitted size. Zooming or shifting artwork
  beyond a page edge clips it to that page.

## Privacy

Your PDF stays on your device. There is no account or upload service. The site
hosts its fonts, scripts and rendering resources. The browser can remember the
language and print settings locally. **Advanced options → Reset** clears the
saved print settings. File names, page selections and PDF data are never saved
in local storage.

## Run locally

You need Flutter 3.50 or later, Node.js 24 with npm, and Python 3.11 or later.

```sh
git clone https://github.com/focale-editor/booklet.git
cd booklet
python3 tool/build.py
python3 -m http.server 8770 --bind 127.0.0.1 --directory build/web
```

Open <http://127.0.0.1:8770/>. The [contributing guide](CONTRIBUTING.md) covers
tests, translations, shared assets and deployment.

## How it works

The landing pages are static HTML. Flutter starts when you select a file.
A Web Worker uses [PdfCore](https://github.com/focale-editor/pdfcore) to place
each original page into a PDF Form XObject and position it on the sheet.
[PDF.js](https://github.com/mozilla/pdf.js) renders the selected side for the
preview. No preview pixels go into the exported document.

## License

Focale Booklet is available under [GPL-3.0-only](LICENSE). The
[shared Dart component](lib/shared) and the
[website theme](https://github.com/focale-editor/website/tree/main/packages/focale-web-theme)
use the MIT license. Third-party fonts and libraries retain their own licenses,
listed on the [notices page](https://focale-editor.github.io/booklet/notices/).
