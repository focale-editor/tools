import 'dart:convert';
import 'dart:typed_data';

import 'package:focale_convert/conversion/formats.dart';
import 'package:focale_convert/conversion/limits.dart';
import 'package:focale_convert/conversion/portable.dart';
import 'package:focale_convert/conversion/raster.dart';
import 'package:focale_convert/conversion/thumbnail.dart';
import 'package:imcodec/imcodec.dart' show Image, ImageFormat, encodeBmp, encodeGif, encodeTga;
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
  test('unsized SVG takes its pixel size from the viewBox', () {
    String size(String attributes) =>
        utf8.decode(sizeSvg(utf8.encode('<svg xmlns="http://www.w3.org/2000/svg" $attributes/>')));
    expect(size('viewBox="0 0 1000 500"'), allOf(contains('width="1000"'), contains('height="500"')));
    expect(size('viewBox="0 0 24 12"'), allOf(contains('width="512"'), contains('height="256"')));
    expect(size('width="100%" height="100%" viewBox="0 0 9000 9000"'), contains('width="4096" height="4096"'));
    for (final String kept in [
      'width="20" height="30" viewBox="0 0 1000 500"',
      'width="20" viewBox="0 0 1000 500"',
      'viewBox="0 0 0 0"',
      'viewBox="invalid"',
      'width="calc(1px + 2px)" viewBox="0 0 10 10"',
    ]) {
      expect(size(kept), contains(kept));
    }
  });
  test('invalid and empty traces fail explicitly', () {
    expect(() => tracePicture(Image(width: 1, height: 1), threshold: 100, compressed: false), throwsFormatException);
    expect(() => checkBytes(Uint8List(0)), throwsFormatException);
    expect(() => decodePortable(Uint8List(23)), throwsFormatException);
  });
  test('the portable worker retains the other registered image formats', () {
    final Image source = Image(width: 4, height: 3)..setPixelRgb(0, 0, 255, 0, 0);
    for (final Uint8List bytes in [encodeBmp(source), encodeGif(source), encodeTga(source)]) {
      expect(usesPortableDecoder(rasterFormat(bytes)), isTrue);
      final Image decoded = decodePortable(bytes);
      expect((decoded.width, decoded.height), (4, 3));
      expect(decoded.bytes.take(4), [255, 0, 0, 255]);
    }
  });
  for (final OutputFormat format in [OutputFormat.ico, OutputFormat.icns]) {
    test('${format.label} keeps its largest representation, alpha and padding', () {
      final Image image = Image(width: 128, height: 64)..setPixelRgba(0, 0, 103, 210, 14, 127);
      final (Uint8List bytes, int width, int height) = encodeIcon(image, format);
      final ImageFormat? detected = rasterFormat(bytes);
      expect(detected, format == OutputFormat.ico ? ImageFormat.ico : ImageFormat.icns);
      expect(usesPortableDecoder(detected), isTrue);
      expect((width, height), (128, 128));
      final Image decoded = decodePortable(bytes);
      expect((decoded.width, decoded.height), (width, height));
      expect(decoded.bytes[3], 0);
      expect(decoded.bytes.skip(32 * 128 * 4).take(4), [103, 210, 14, 127]);
      expect(rasterFormat(thumbnail(decoded)), ImageFormat.png);
    });
    test('${format.label} exposes standard output sizes and supports conversion between icons', () {
      final Image image = Image(width: 95, height: 60);
      final (Uint8List bytes, int width, int height) = encodeIcon(image, format);
      expect((width, height), (64, 64));
      final OutputFormat other = format == OutputFormat.ico ? OutputFormat.icns : OutputFormat.ico;
      final (Uint8List converted, _, _) = encodeIcon(decodePortable(bytes), other);
      expect(converted, isNot(bytes));
      expect(decodePortable(converted).bytes, everyElement(0));
    });
  }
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
    test('JPEG composites transparent and translucent pixels on white', () async {
      for (final (List<int> pixel, List<int> expected) in [
        ([0, 0, 0, 0], [255, 255, 255]),
        ([200, 0, 0, 128], [227, 127, 127]),
        ([180, 120, 23, 255], [180, 120, 23]),
      ]) {
        final Image image = Image(width: 16, height: 16);
        for (int i = 0; i < 256; i++) {
          image.setPixelRgba(i % 16, i ~/ 16, pixel[0], pixel[1], pixel[2], pixel[3]);
        }
        final Uint8List encoded = await encodeRaster(image, format: OutputFormat.jpg, quality: 100);
        final Image decoded = await decodeRaster(encoded, rasterFormat(encoded)!);
        for (int channel = 0; channel < 3; channel++) {
          expect(decoded.bytes[channel], closeTo(expected[channel], 3));
        }
        expect(image.bytes.take(4), pixel, reason: 'the source stays untouched');
      }
    });
    for (final OutputFormat format in OutputFormat.values.where(
      (f) => f != OutputFormat.pdf && !f.vector && !f.portable && f.iconLimit == null,
    )) {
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
