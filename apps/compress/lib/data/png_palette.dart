import 'dart:typed_data';

/// A PNG color table and its index for each pixel, in reading order.
typedef IndexedPixels = ({Uint8List rgba, Uint8List indices});

/// Builds a bounded histogram once for all palette trials at one resolution.
final class PngPalette {
  /// Straight-alpha source samples, kept intact across trials.
  final ByteData _source;

  /// Small palettes retain all eight bits of every channel.
  final Map<int, _Sample> _exact = {};

  /// Dense lookup table for photographs, allocated only on overflow.
  List<_Sample?>? _bins;

  /// Occupied cells for the palette search.
  late final List<_Sample> _samples;

  /// Counts exact RGBA values for graphics and bins high-color images.
  PngPalette(Uint8List pixels) : _source = ByteData.sublistView(pixels) {
    for (int i = 0; i < pixels.length; i += 4) {
      final int color = _source.getUint32(i);
      (_exact[color] ??= _Sample()).add(color);
      if (_exact.length > 32768) {
        _binRemaining(i + 4);
        break;
      }
    }
    _samples = _bins?.whereType<_Sample>().toList() ?? _exact.values.toList();
    for (final sample in _samples) {
      sample.normalize();
    }
  }

  /// Uses 5 bits per opaque RGB channel or 4 per translucent RGBA channel.
  ///
  /// The extra slot shares all invisible colors. Only the lookup key loses
  /// precision, since the sums still use every original channel value.
  static int _key(int color) {
    final int alpha = color & 255;
    if (alpha == 0) return 0x18000;
    if (alpha == 255) {
      return ((color >>> 17) & 0x7c00) | ((color >>> 14) & 0x3e0) | ((color >>> 11) & 31);
    }
    return 0x8000 + (((color >>> 16) & 0xf000) | ((color >>> 12) & 0xf00) | ((color >>> 8) & 0xf0) | (alpha >>> 4));
  }

  /// Switches once to direct addressing without rescanning the original.
  void _binRemaining(int offset) {
    final List<_Sample?> bins = _bins = List.filled(0x18001, null);
    for (final entry in _exact.entries) {
      (bins[_key(entry.key)] ??= _Sample()).merge(entry.value);
    }
    _exact.clear();
    for (int i = offset; i < _source.lengthInBytes; i += 4) {
      final int color = _source.getUint32(i);
      (bins[_key(color)] ??= _Sample()).add(color);
    }
  }

  /// Upper bound on the number of useful palette entries.
  int get length => _samples.length;

  /// Preserves exact colors when they fit and otherwise clusters similar shades.
  IndexedPixels reduce(int maximum) {
    RangeError.checkValueInInterval(maximum, 2, 256, 'maximum');
    if (length <= maximum && _bins == null) {
      // Preserve even the hidden RGB of fully transparent pixels in an exact fit.
      final ByteData table = ByteData(length * 4);
      int index = 0;
      for (final entry in _exact.entries) {
        table.setUint32(index * 4, entry.key);
        entry.value.index = index++;
      }
      return (rgba: table.buffer.asUint8List(), indices: _indices(exact: true));
    }
    final List<_Sample> colors;
    if (length <= maximum) {
      colors = _samples;
    } else {
      colors = _clusters(maximum);
    }
    colors.sort((a, b) => a.alpha.compareTo(b.alpha));
    final Uint8List rgba = Uint8List(colors.length * 4);
    for (int i = 0; i < colors.length; i++) {
      final _Sample color = colors[i]..index = i;
      color.write(rgba, i * 4);
    }
    return (rgba: rgba, indices: _indices(exact: length <= maximum));
  }

  /// Maps the original pixels directly to this trial's palette.
  Uint8List _indices({required bool exact}) {
    final Uint8List indices = Uint8List(_source.lengthInBytes ~/ 4);
    int lookup(_Sample sample) => (exact ? sample : sample.nearest!).index;
    final List<_Sample?>? bins = _bins;
    if (bins == null) {
      for (int i = 0; i < indices.length; i++) {
        indices[i] = lookup(_exact[_source.getUint32(i * 4)]!);
      }
    } else {
      final Uint8List table = Uint8List(bins.length);
      for (int i = 0; i < bins.length; i++) {
        final _Sample? sample = bins[i];
        if (sample != null) table[i] = lookup(sample);
      }
      for (int i = 0; i < indices.length; i++) {
        indices[i] = table[_key(_source.getUint32(i * 4))];
      }
    }
    return indices;
  }

  /// Reserves alpha endpoints before splitting the most variable color group.
  List<_Sample> _clusters(int maximum) {
    final List<_Sample> clear = [], solid = [], partial = [];
    for (final sample in _samples) {
      if (sample.alpha == 0) {
        clear.add(sample);
      } else if (sample.alpha == 255) {
        solid.add(sample);
      } else {
        partial.add(sample);
      }
    }
    final List<_Box> boxes = [if (clear.isNotEmpty) _Box(samples: clear), if (solid.isNotEmpty) _Box(samples: solid)];
    // With just two slots, map soft edges to the nearest alpha endpoint.
    final bool binaryAlpha = boxes.length == maximum;
    if (partial.isNotEmpty && !binaryAlpha) boxes.add(_Box(samples: partial));
    while (boxes.length < maximum) {
      final _Box box = boxes.reduce((a, b) => a.error >= b.error ? a : b);
      if (box.error <= 0) break;
      final List<_Sample> low = [], high = [];
      for (final sample in box.samples) {
        (sample.channels[box.axis] < box.center.channels[box.axis] ? low : high).add(sample);
      }
      if (low.isEmpty || high.isEmpty) break;
      boxes
        ..remove(box)
        ..add(_Box(samples: low))
        ..add(_Box(samples: high));
    }
    // A cut along one axis can separate close colors. Assign each occupied
    // cell to its nearest center, then recompute the mean from those members.
    final Map<_Sample, _Sample> refined = {};
    for (final sample in _samples) {
      double best = double.infinity;
      late _Sample closest;
      for (final box in boxes) {
        final _Sample center = box.center;
        if (sample.alpha != center.alpha && (sample.endpoint || !binaryAlpha && center.endpoint)) continue;
        final double distance = sample.distance(center);
        if (distance < best) {
          closest = center;
          best = distance;
        }
      }
      final _Sample color = refined[closest] ??= _Sample();
      sample.nearest = color;
      // Do not tint transparent backgrounds or soften opaque interiors.
      if (!binaryAlpha || sample.endpoint) color.accumulate(sample);
    }
    for (final color in refined.values) {
      color.normalize();
    }
    return refined.values.toList();
  }
}

/// Population-weighted coordinates in premultiplied RGBA space.
final class _Sample {
  /// Centering RGB on mid-gray balances the error over light and dark mattes.
  final List<double> channels = [0, 0, 0, 0];

  /// Number of original pixels represented by this cell.
  int count = 0;

  /// Index assigned after ordering the PNG table.
  int index = 0;

  /// Color selected for this cell by the latest reduction.
  _Sample? nearest;

  /// Mean coverage, in byte units.
  double get alpha => channels[3];

  /// Fully transparent and fully opaque pixels reserve separate entries.
  bool get endpoint => alpha == 0 || alpha == 255;

  /// Adds a packed, straight-alpha pixel to the running sums.
  void add(int rgba) {
    final int a = rgba & 255;
    final double coverage = a / 255;
    channels[0] += ((rgba >>> 24) - 128) * coverage;
    channels[1] += (((rgba >>> 16) & 255) - 128) * coverage;
    channels[2] += (((rgba >>> 8) & 255) - 128) * coverage;
    channels[3] += a;
    count++;
  }

  /// Combines unnormalized cells when reducing histogram precision.
  void merge(_Sample other) {
    count += other.count;
    for (int i = 0; i < 4; i++) {
      channels[i] += other.channels[i];
    }
  }

  /// Includes the population of a normalized sample in this color's sums.
  void accumulate(_Sample sample) {
    count += sample.count;
    for (int i = 0; i < 4; i++) {
      channels[i] += sample.channels[i] * sample.count;
    }
  }

  /// Converts channel sums to a representative color.
  void normalize() {
    for (int i = 0; i < 4; i++) {
      channels[i] /= count;
    }
  }

  /// Squared error in the same space used to subdivide the palette.
  double distance(_Sample other) {
    final double r = channels[0] - other.channels[0];
    final double g = channels[1] - other.channels[1];
    final double b = channels[2] - other.channels[2];
    final double a = alpha - other.alpha;
    return r * r + 2 * g * g + b * b + a * a;
  }

  /// Converts a mean back to straight alpha for PLTE and tRNS.
  void write(Uint8List rgba, int offset) {
    for (int i = 0; i < 3; i++) {
      rgba[offset + i] = alpha == 0 ? 0 : (channels[i] * 255 / alpha + 128).round().clamp(0, 255);
    }
    rgba[offset + 3] = alpha.round();
  }
}

/// A population of related colors and the best axis for its next cut.
final class _Box {
  /// Histogram cells represented by this palette entry.
  final List<_Sample> samples;

  /// Weighted mean of all cells in the box.
  final _Sample center = _Sample();

  /// Channel with the largest weighted variance.
  int axis = 0;

  /// Contribution of that channel to total squared error.
  double error = 0;

  /// Measures the benefit of subdividing this group.
  _Box({required this.samples}) {
    final List<double> squares = [0, 0, 0, 0];
    for (final sample in samples) {
      center.accumulate(sample);
      for (int i = 0; i < 4; i++) {
        final double value = sample.channels[i];
        squares[i] += value * value * sample.count;
      }
    }
    center.normalize();
    if (samples.length < 2) return;
    for (int i = 0; i < 4; i++) {
      final double mean = center.channels[i];
      final double variance = (squares[i] - mean * mean * center.count) * (i == 1 ? 2 : 1);
      if (variance > error) {
        error = variance;
        axis = i;
      }
    }
  }
}
