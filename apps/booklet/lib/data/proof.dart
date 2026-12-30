import 'dart:convert';

import 'package:pdfcore/pdfcore.dart';

/// Creates vector artwork with one shared standard font for all pages.
PdfDocument vectorDocument(List<String> programs) {
  final PdfEditor editor = PdfEditor(
    document: PdfDocument.fromPages(
      pages: [
        for (final String program in programs) PdfPageSource(width: 420, height: 594, content: ascii.encode(program)),
      ],
    ),
  );
  final PdfReference font = editor.addObject(
    value: PdfDictionary(
      values: {
        'Type': PdfName(value: 'Font'),
        'Subtype': PdfName(value: 'Type1'),
        'BaseFont': PdfName(value: 'Helvetica-Bold'),
      },
    ),
  );
  for (int i = 0; i < programs.length; i++) {
    editor.setPageResource(pageIndex: i, category: 'Font', name: 'F', value: font);
  }
  return editor.document;
}

/// Numbered pages with a clear top edge for calibrating manual duplex.
PdfDocument proof([int count = 4]) => vectorDocument([
  for (int page = 1; page <= count; page++)
    '''
0.2 G 2 w 24 24 372 546 re S
210 418 m 210 530 l 181 501 m 210 530 l 239 501 l 7 w S
BT /F 140 Tf ${page < 10 ? 171 : 132} 238 Td ($page) Tj ET
BT /F 18 Tf 147 74 Td (Focale Booklet) Tj ET
''',
]);
