import 'dart:convert';
import 'dart:typed_data';

import 'package:focale_convert/conversion/formats.dart';
import 'package:focale_convert/conversion/portable.dart';
import 'package:focale_convert/conversion/raster.dart';
import 'package:focale_convert/conversion/thumbnail.dart';
import 'package:imcodec_native/imcodec_native.dart' show Image;
import 'package:test/test.dart';

void main() {
  test('tracing emits a closed outline and a transparent hole', () {
    final Image image = Image(width: 3, height: 3);
    for (int i = 0; i < 9; i++) {
      if (i != 4) image.setPixelRgb(i % 3, i ~/ 3, 0, 0, 0);
    }
    final Uint8List zipped = tracePicture(image, threshold: 128, compressed: true);
    final String svg = utf8.decode(transcodeSvg(zipped, compressed: false));
    expect(svg, contains('fill-rule="evenodd"'));
    expect('M'.allMatches(svg), hasLength(2));
    expect(svg, isNot(contains('<image')));
  });
  test('SVG and SVGZ keep the original paths and text', () {
    final Uint8List svg = utf8.encode(
      '<svg xmlns="http://www.w3.org/2000/svg"><path d="M1 2L2 3"/><text>Crème</text></svg>',
    );
    final Uint8List packed = transcodeSvg(svg, compressed: true);
    expect(packed.take(2), [31, 139]);
    expect(transcodeSvg(packed, compressed: false), svg);
    expect(() => transcodeSvg(utf8.encode('<html/>'), compressed: false), throwsFormatException);
  });
  test('invalid and empty traces fail explicitly', () {
    expect(() => tracePicture(Image(width: 1, height: 1), threshold: 100, compressed: false), throwsFormatException);
    expect(() => checkBytes(Uint8List(0)), throwsFormatException);
    expect(() => decodePortable(Uint8List(23)), throwsFormatException);
  });
  group('registered codecs', () {
    setUpAll(initializeCodecs);
    test('a preview bounds the long edge and preserves transparency on offset buffers', () async {
      final Uint8List bytes = Uint8List.view(Uint8List(1600 * 16 * 4 + 1).buffer, 1);
      final Image image = Image.fromRgba(bytes: bytes, width: 1600, height: 16, copy: false);
      image.setPixelRgba(1, 1, 180, 120, 23, 71);
      final Uint8List encoded = thumbnail(image);
      final Image preview = await decodeRaster(encoded, rasterFormat(encoded)!);
      expect((preview.width, preview.height), (800, 8));
      expect(preview.bytes.take(4), [180, 120, 23, 71]);
      expect(preview.bytes.last, 0);
    });
    for (final OutputFormat format in OutputFormat.values.where((f) => !f.vector)) {
      test('round trip ${format.label}', () async {
        final Image image = Image(width: 64, height: 48);
        image.setPixelRgba(0, 0, 180, 120, 23, 255);
        final Uint8List encoded = await encodeRaster(image, format: format);
        final Image decoded = await decodeRaster(encoded, rasterFormat(encoded)!);
        expect((decoded.width, decoded.height), (64, 48));
        if (!format.quality) expect(decoded.bytes, image.bytes);
        if (format == OutputFormat.jpg) expect(decoded.bytes.last, 255);
      });
    }
  });
}
