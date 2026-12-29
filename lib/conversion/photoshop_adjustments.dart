part of 'photoshop.dart';

/// Applies independent channel transfer functions without baking intermediate pixels.
ColorAdjustment _transfer(double Function(double value, int channel) transform) =>
    (color) => (transform(color.$1, 0), transform(color.$2, 1), transform(color.$3, 2));

/// Builds a pointwise adjustment or refuses an operation needing an unavailable source.
ColorAdjustment _adjustment(PsdAdjustment adjustment) {
  switch (adjustment) {
    case PsdInvertAdjustment():
      return _transfer((value, _) => 1 - value);
    case PsdSingleValueAdjustment(:final type, :final value) when value >= 1 && value <= 256:
      if (type == .threshold) {
        // The threshold is inclusive and compares a rounded eight-bit luma.
        return (rgb) =>
            ((.299 * rgb.$1 + .587 * rgb.$2 + .114 * rgb.$3) * 255).round() >= value ? (1, 1, 1) : (0, 0, 0);
      }
      if (value < 2) {
        throw const _UnsupportedStack();
      }
      // Divide the 256 input codes into equal bands before mapping the
      // resulting indices to the full output range.
      return _transfer((sample, _) => ((sample.clamp(0, 1) * 255).round() * value ~/ 256) / (value - 1));
    case PsdExposureAdjustment(:final exposure, :final offset, :final gamma)
        when exposure.abs() <= 20 && offset.isFinite && gamma > 0 && gamma.isFinite:
      final double scale = math.pow(2, exposure).toDouble();
      return _transfer((sample, _) {
        // Photoshop applies stops and offset to gamma-2.2 linearized samples.
        final double exposed = math.pow(sample.clamp(0, 1), 2.2) * scale + offset;
        return math.pow(exposed.clamp(0, 1), 1 / (2.2 * gamma)).toDouble();
      });
    case PsdHueSaturationAdjustment(:final master, :final ranges, colorize: false)
        when ranges.every((r) => r.values.hue == 0 && r.values.saturation == 0 && r.values.lightness == 0):
      return (rgb) => AdjustmentOps.hueSaturation(
        rgb,
        hueTurns: master.hue / 360,
        saturation: master.saturation / 100,
        lightness: master.lightness / 100,
      );
    case PsdLevelsAdjustment(:final records, :final extendedRecords)
        when records.isNotEmpty &&
            records.skip(4).every((record) => record.isIdentity) &&
            extendedRecords.every((record) => record.isIdentity):
      if (records.any((record) => record.gamma <= 0 || record.inputCeiling <= record.inputFloor)) {
        throw const _UnsupportedStack();
      }
      double apply(double value, int index) {
        if (index >= records.length || records[index].isIdentity) {
          return value;
        }
        final PsLevelRecord record = records[index];
        final double normalized = ((value * 255 - record.inputFloor) / (record.inputCeiling - record.inputFloor)).clamp(
          0,
          1,
        );
        return (record.outputFloor +
                math.pow(normalized, 1 / record.gammaValue) * (record.outputCeiling - record.outputFloor)) /
            255;
      }
      return _transfer((sample, channel) => apply(apply(sample, channel + 1), 0));
    case PsdCurvesAdjustment(:final curves, :final extendedCurves):
      final Map<int, Float64List> tables = {};
      for (final PsdCurve curve in extendedCurves.isEmpty ? curves : extendedCurves) {
        if (curve.channel < 0 ||
            curve.channel > 3 ||
            !curve.hasStrictlyIncreasingInputs ||
            curve.points.length < 2 ||
            curve.points.length > 256 ||
            tables.containsKey(curve.channel)) {
          throw const _UnsupportedStack();
        }
        tables[curve.channel] = curve.toLookupTable(size: 4097);
      }
      double apply(double value, int index) {
        final Float64List? samples = tables[index];
        if (samples == null) {
          return value;
        }
        final double at = value.clamp(0, 1) * 4096;
        final int low = at.floor();
        return (samples[low] + (samples[at.ceil()] - samples[low]) * (at - low)) / 255;
      }
      return _transfer((sample, channel) => apply(apply(sample, channel + 1), 0));
    case PsdDescriptorAdjustment(type: .vibrance, :final descriptor):
      final double vibrance = (descriptor.scalarValue('vibrance') ?? descriptor.scalarValue('Vibr') ?? 0) / 100;
      final double saturation = (descriptor.scalarValue('Strt') ?? descriptor.scalarValue('saturation') ?? 0) / 100;
      return (color) => AdjustmentOps.vibrance(color, vibrance: vibrance, saturation: saturation);
    default:
      throw const _UnsupportedStack();
  }
}
