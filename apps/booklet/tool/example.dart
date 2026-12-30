import 'dart:io';
import 'dart:math';

import 'package:focale_booklet/data/proof.dart';
import 'package:pdfcore/pdfcore.dart';

/// A small, printable travel sketchbook for trying the workspace without a file.
void main() {
  final PdfDocument doc = vectorDocument([for (int n = 1; n <= 8; n++) _landscape(n)]);
  File('build/web/example.pdf').writeAsBytesSync(const PdfCodec().encode(doc));
}

/// Draws a different valley on each page with a consistent illustrated cover.
String _landscape(int n) {
  final Random random = Random(n);
  final bool cover = n == 1 || n == 8;
  final int x = n.isOdd ? 297 : 110;
  final StringBuffer art = StringBuffer('''
0.96 0.95 0.91 rg 0 0 420 594 re f
q
${cover ? '0 0 420 594' : '30 120 360 422'} re W n
0.74 0.85 0.9 rg 0 0 420 594 re f
1 0.81 0.49 rg
${x - 46} 359 m ${x - 46} 420 ${x + 46} 420 ${x + 46} 359 c
${x + 46} 298 ${x - 46} 298 ${x - 46} 359 c f
''');
  for (int layer = 0; layer < 4; layer++) {
    final String color = ['0.53 0.69 0.77', '0.3 0.5 0.61', '0.14 0.33 0.45', '0.07 0.16 0.27'][layer];
    art.write('$color rg 0 0 m ');
    for (int i = 0; i <= 14; i++) {
      final int y = 240 - 52 * layer + random.nextInt(78) + (7 - i).abs() * 8;
      art.write('${30 * i} $y l ');
    }
    art.writeln('420 0 l f');
  }
  art.writeln('Q 0.07 0.16 0.27 rg');
  if (n == 1) {
    art.writeln('BT /F 64 Tf 34 484 Td (Alpes) Tj /F 15 Tf 3 -32 Td (FOCALE     /     2026) Tj ET');
  } else if (n == 8) {
    art.writeln('1 g BT /F 16 Tf 183 48 Td (Focale) Tj ET');
  } else {
    final String name = ['Annecy', 'Chamonix', 'Vercors', 'Briancon', 'Queyras', 'Mercantour'][n - 2];
    art.writeln('BT /F 24 Tf 30 68 Td ($name) Tj /F 15 Tf 340 0 Td (0$n) Tj ET');
  }
  return art.toString();
}
