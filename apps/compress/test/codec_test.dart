import 'dart:typed_data';

import 'package:animcodec/animcodec.dart' as anim;
import 'package:focale_compress/data/image_codec.dart';
import 'package:focale_compress/domain/compression.dart';
import 'package:focale_raster/codec.dart';
import 'package:imcodec/imcodec.dart' as img;
import 'package:test/test.dart';

/// Use the actual browser processing path with resizing forbidden.
Future<Result> _process(Uint8List data, Options options) =>
    processImage(data, options, check: () {}, resize: (image, width, height) => throw StateError('Unexpected resize'));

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
