import 'dart:typed_data';

import 'package:animcodec/animcodec.dart' as anim;
import 'package:focale_compress/data/image_codec.dart';
import 'package:focale_compress/data/indexed_png.dart';
import 'package:focale_compress/domain/compression.dart';
import 'package:focale_raster/codec.dart';
import 'package:imcodec/imcodec.dart' as img;
import 'package:test/test.dart';

/// Use the actual browser processing path with resizing forbidden.
Future<Result> _process(Uint8List data, Options options) => processImage(
  data,
  options,
  check: () {},
  palette: (image, maximum, target) async => encodePalettePng(image.bytes, image.width, image.height, maximum, target),
  resize: (image, width, height) => throw StateError('Unexpected resize'),
);

void main() {
  final img.Image image = img.Image(width: 63, height: 40);
  for (int i = 0; i < image.bytes.length; i++) {
    image.bytes[i] = (i * 131 + 17) % 256;
  }
  setUpAll(initializeCodecs);
  for (final format in formats) {
    test('actual ${format.name} bytes are recognized and keep their dimensions', () async {
      final Uint8List data = await encodeStill(image, format: format, quality: 98);
      expect(identify(data), format);
      final Result compressed = await _process(data, defaults);
      expect(compressed.output.bytes.length, lessThanOrEqualTo(data.length));
      expect(identify(compressed.output.bytes), format);
      final img.Image reopened = await decodeRaster(compressed.output.bytes, rasterFormat(compressed.output.bytes)!);
      expect((reopened.width, reopened.height), (63, 40));
      if (format == StillFormat.png) expect(reopened.bytes, image.bytes);
    });
  }
  test('PNG target reduces the palette at full size and reports the measured result', () async {
    final img.Image photo = img.Image(width: 128, height: 128);
    int seed = 127;
    for (int i = 0; i < photo.bytes.length; i += 4) {
      seed = (seed * 1664525 + 1013904223) & 0xffffffff;
      photo.bytes.setAll(i, [seed >>> 24, (seed >>> 16) & 255, (seed >>> 8) & 255, 255]);
    }
    final Uint8List png = img.encodePng(photo);
    final Result result = await _process(png, (format: null, quality: 82, pngColors: 256, targetKib: 6, resize: false));
    final Candidate output = result.output;
    expect(result.original, isFalse);
    expect(output.colors, inInclusiveRange(2, 8));
    expect(output.quality, isNull);
    expect(output.bytes.length, lessThanOrEqualTo(6 * 1024));
    expect(output.bytes[25], 3);
    final img.Image decoded = await decodeRaster(output.bytes, img.ImageFormat.png);
    expect((decoded.width, decoded.height), (128, 128));
    expect(hasTransparency(decoded), isFalse);
  });

  test('PNG keeps an already smaller original and clears palette details', () async {
    final Uint8List png = img.encodePng(img.Image(width: 1, height: 1));
    final Result result = await _process(png, (
      format: null,
      quality: 82,
      pngColors: 16,
      targetKib: null,
      resize: false,
    ));
    expect(result.original, isTrue);
    expect(result.output.bytes, same(png));
    expect(result.output.colors, isNull);
  });

  test('PNG palette does not change other formats in a batch', () async {
    final Result result = await _process(img.encodePng(image), (
      format: .jpg,
      quality: 72,
      pngColors: 16,
      targetKib: null,
      resize: false,
    ));
    expect(result.output.quality, 72);
    expect(result.output.colors, isNull);
    expect(identify(result.output.bytes), StillFormat.jpg);
  });

  test('AVIF preview preserves the decoded image without changing the download', () async {
    final Uint8List data = await encodeStill(image, format: StillFormat.avif);
    final Uint8List preview = await previewBytes(data);
    expect(identify(data), StillFormat.avif);
    expect(identify(preview), StillFormat.png);
    final img.Image decoded = await decodeRaster(data, rasterFormat(data)!);
    final img.Image shown = await decodeRaster(preview, rasterFormat(preview)!);
    expect(shown.bytes, decoded.bytes);
    expect(await previewBytes(preview), same(preview));
  });

  test('JPEG only warns about real transparent pixels', () async {
    final Result result = await _process(img.encodePng(image), (
      format: .jpg,
      quality: 75,
      pngColors: null,
      targetKib: null,
      resize: false,
    ));
    expect(result.transparent, isTrue);
    expect(identify(result.output.bytes), StillFormat.jpg);
  });
  for (final format in [anim.AnimationFormat.apng, anim.AnimationFormat.webp]) {
    test('rejects ${format.name} animations without flattening', () {
      final anim.RasterAnimation sequence = anim.RasterAnimation(
        width: image.width,
        height: image.height,
        frames: [
          for (int i = 0; i < 2; i++)
            anim.RasterAnimationFrame(image: image, duration: const Duration(milliseconds: 120)),
        ],
      );
      final Uint8List bytes = anim.encodeAnimation(sequence, format: format);
      expect(() => identify(bytes), throwsA(Problem.animated));
    });
  }
  test('AVIF sequence brand takes precedence over its still fallback', () {
    final Uint8List data = Uint8List.fromList([0, 0, 0, 20, ...'ftypavis'.codeUnits, 0, 0, 0, 0, ...'avif'.codeUnits]);
    expect(() => identify(data), throwsA(Problem.animated));
  });
  test('rejects an unsupported signature', () => expect(() => identify(Uint8List(24)), throwsA(Problem.unsupported)));
}
