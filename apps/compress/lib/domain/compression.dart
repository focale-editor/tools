import 'dart:math' as math;
import 'dart:typed_data';

import 'package:focale_raster/codec.dart';

/// Formats whose still encoders are available in Compress.
const List<StillFormat> formats = [StillFormat.jpg, StillFormat.png, StillFormat.webp, StillFormat.avif];

/// Available upper bounds for indexed PNG. Null keeps the lossless encoder.
const List<int> paletteSizes = [256, 128, 64, 32, 16, 8, 4, 2];

/// Immutable settings for every member of a batch. Null format keeps each source format.
typedef Options = ({StillFormat? format, int quality, int? pngColors, int? targetKib, bool resize});

/// Start conservatively without changing dimensions or formats.
const Options defaults = (format: null, quality: 82, pngColors: null, targetKib: null, resize: false);

/// Actual bytes and dimensions of a candidate, including its lossy setting when applicable.
typedef Candidate = ({Uint8List bytes, int width, int height, int? quality, int? colors});

/// Data for download, comparison and contextual notices.
typedef Result = ({
  Candidate output,
  StillFormat format,
  bool original,
  bool transparent,
  bool metadata,
  bool highDepth,
});

/// Failures with distinct remedies.
enum Problem {
  /// File count or input byte limit exceeded.
  limit,

  /// Still images only.
  animated,

  /// Corrupt, too large or unsupported image.
  unsupported,

  /// Combined output is larger than the queue budget.
  outputLimit,

  /// Browser could not prepare the ZIP.
  archive,
}

/// Searches for the highest tested quality below a byte ceiling.
///
/// A quality scale is not guaranteed to be monotonic. Keep actual trial bytes
/// rather than predicting the final size or encoding the winning setting again.
Future<Candidate> optimize({
  required Options options,
  required bool png,
  required Future<Candidate> Function(int quality, double scale) encode,
}) async {
  final int? goal = options.targetKib;
  if (goal == null) return encode(options.quality, 1);
  if (goal <= 0) throw ArgumentError.value(goal, 'targetKib');
  final int limit = goal * 1024;
  Candidate? smallest;
  double scale = 1;
  for (int attempt = 0; attempt < (options.resize ? 4 : 1); attempt++) {
    int low = 1;
    int high = 100;
    Candidate? best;
    do {
      final int quality = (low + high) ~/ 2;
      final Candidate trial = await encode(quality, scale);
      if (smallest == null || trial.bytes.length < smallest.bytes.length) smallest = trial;
      if (trial.bytes.length <= limit) {
        best = trial;
        low = quality + 1;
      } else {
        high = quality - 1;
      }
    } while (!png && low <= high);
    if (best != null) return best;
    if (smallest.width == 1 && smallest.height == 1) break;
    scale *= math.min(.85, .95 * math.sqrt(limit / smallest.bytes.length));
  }
  return smallest ?? (throw StateError('No compression candidate'));
}

/// Avoids enlarging a file when the output still has the original format.
Future<Result> compress({
  required Uint8List bytes,
  required StillFormat input,
  required int width,
  required int height,
  required Options options,
  required Future<Candidate> Function(int quality, double scale) encode,
  bool transparent = false,
  bool metadata = false,
  bool highDepth = false,
}) async {
  final StillFormat format = options.format ?? input;
  final bool same = input == format;
  final bool fits = options.targetKib != null && bytes.length <= options.targetKib! * 1024;
  final Candidate? trial = same && fits
      ? null
      : await optimize(options: options, png: format == StillFormat.png, encode: encode);
  final bool keep = trial == null || same && trial.bytes.length >= bytes.length;
  return (
    output: keep ? (bytes: bytes, width: width, height: height, quality: null, colors: null) : trial,
    format: format,
    original: keep,
    transparent: !keep && transparent && format == StillFormat.jpg,
    metadata: !keep && metadata,
    highDepth: !keep && highDepth,
  );
}
