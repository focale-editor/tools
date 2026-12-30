import 'dart:typed_data';

import 'package:focale_compress/domain/compression.dart';
import 'package:test/test.dart';

/// Deterministic output sizes for the search boundary tests.
Candidate _image(int count, {int? quality, double scale = 1}) => (
  bytes: Uint8List(count),
  width: (100 * scale).round(),
  height: (100 * scale).round(),
  quality: quality,
  colors: null,
);

void main() {
  const Options target = (format: null, quality: 82, pngColors: null, targetKib: 2, resize: false);

  test('quality search retains the best measured result below the limit', () async {
    int calls = 0;
    final Candidate best = await optimize(
      options: target,
      png: false,
      encode: (q, scale) async {
        calls++;
        return _image(q * 31, quality: q);
      },
    );
    expect(best.quality, 66);
    expect(best.bytes.length, 2046);
    expect(calls, lessThanOrEqualTo(7));
  });

  test('unreachable target keeps smallest attempt without shrinking', () async {
    final Candidate best = await optimize(
      options: target,
      png: false,
      encode: (q, scale) async => _image(3000 + q, scale: scale),
    );
    expect(best.bytes.length, 3001);
    expect(best.width, 100);
  });

  test('PNG tries one compression level per permitted resolution', () async {
    final List<double> scales = [];
    final Candidate best = await optimize(
      options: (format: null, quality: 82, pngColors: null, targetKib: 2, resize: true),
      png: true,
      encode: (q, scale) async {
        scales.add(scale);
        return _image((8192 * scale * scale).round(), scale: scale);
      },
    );
    expect(scales, hasLength(2));
    expect(best.bytes.length, lessThanOrEqualTo(2048));
    expect(best.width, lessThan(100));
  });

  test('already fitting originals bypass encoding and preserve metadata', () async {
    final Uint8List bytes = Uint8List(2048);
    final Result result = await compress(
      bytes: bytes,
      input: .jpg,
      width: 12,
      height: 8,
      options: target,
      metadata: true,
      encode: (q, scale) => throw StateError('unexpected encode'),
    );
    expect(result.original, isTrue);
    expect(result.output.bytes, same(bytes));
    expect(result.metadata, isFalse);
  });

  test('same-format expansion preserves the original even in quality mode', () async {
    final Uint8List bytes = Uint8List(512);
    final Result result = await compress(
      bytes: bytes,
      input: .webp,
      width: 12,
      height: 8,
      options: defaults,
      encode: (q, scale) async => _image(900),
    );
    expect(result.output.bytes, same(bytes));
  });

  test('a requested format change never mislabels an untouched original', () async {
    final Result result = await compress(
      bytes: Uint8List(10),
      input: .png,
      width: 12,
      height: 8,
      options: (format: .jpg, quality: 80, pngColors: null, targetKib: null, resize: false),
      transparent: true,
      encode: (q, scale) async => _image(900, quality: q),
    );
    expect(result.output.quality, 80);
    expect(result.original, isFalse);
    expect(result.transparent, isTrue);
  });

  test('a missing or zero target is not a request for maximum compression', () async {
    await expectLater(
      optimize(
        options: (format: null, quality: 80, pngColors: null, targetKib: 0, resize: true),
        png: false,
        encode: (q, scale) async => _image(0),
      ),
      throwsArgumentError,
    );
  });
}
