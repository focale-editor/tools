/// Formats that can be downloaded from a single still-picture conversion.
enum OutputFormat {
  /// Lossless RGBA.
  png('PNG'),

  /// Opaque picture, composited against white.
  jpg('JPEG', quality: true),

  /// WebP with alpha.
  webp('WebP', quality: true),

  /// AV1 still picture.
  avif('AVIF', quality: true),

  /// HEVC still picture.
  heic('HEIC', quality: true),

  /// Lossless JPEG XL.
  jxl('JPEG XL'),

  /// Flat TIFF.
  tiff('TIFF'),

  /// Quite OK Image.
  qoi('QOI'),

  /// Editable paths or preserved SVG markup.
  svg('SVG'),

  /// Compressed editable vector document.
  svgz('SVGZ'),

  /// Windows icon with bitmap and PNG representations.
  ico('ICO', iconLimit: 256),

  /// Apple icon with standard and Retina representations.
  icns('ICNS', iconLimit: 1024);

  /// Human-readable format name.
  final String label;

  /// Whether this encoder accepts a lossy quality setting.
  final bool quality;

  /// Maximum edge in pixels for a multi-resolution icon.
  final int? iconLimit;

  /// Creates a format whose identifier doubles as the file extension.
  const OutputFormat(this.label, {this.quality = false, this.iconLimit});

  /// Short name shown in the compact format grid and format list.
  String get shortLabel => this == jxl ? 'JXL' : label;

  /// Whether the output is a vector document.
  bool get vector => this == svg || this == svgz;
}

/// Canonical source extensions and labels for file selection and public URLs.
final Map<String, String> inputFormats = {
  for (final OutputFormat format in OutputFormat.values) format.name: format.shortLabel,
  'psd': 'PSD',
  'psb': 'PSB',
  'gif': 'GIF',
  'bmp': 'BMP',
  'tga': 'TGA',
  'exr': 'EXR',
};

/// Additional filename extensions understood by the same signature detectors.
const List<String> inputAliases = ['jpeg', 'heif', 'tif', 'apng'];
