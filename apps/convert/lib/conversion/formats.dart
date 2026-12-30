/// Available output containers for pictures, animations and documents.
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
  icns('ICNS', iconLimit: 1024),

  /// Indexed picture or animation.
  gif('GIF'),

  /// Animated PNG with full alpha.
  apng('APNG'),

  /// Windows bitmap.
  bmp('BMP'),

  /// Truevision Targa.
  tga('TGA'),

  /// Scene-linear OpenEXR.
  exr('OpenEXR'),

  /// Photoshop document with a single rendered layer.
  psd('PSD'),

  /// Photoshop large document.
  psb('PSB'),

  /// GIMP document with a single rendered layer.
  xcf('XCF'),

  /// One image per document, kept at 96 pixels per inch.
  pdf('PDF'),

  /// Portable RGB project with one rendered raster.
  focale('Focale'),

  /// Editable monochrome paths in a vector project.
  fvector('FVector');

  /// Human-readable format name.
  final String label;

  /// Whether this encoder accepts a lossy quality setting.
  final bool quality;

  /// Maximum edge in pixels for a multi-resolution icon.
  final int? iconLimit;

  /// Creates a format whose identifier doubles as the file extension.
  const OutputFormat(this.label, {this.quality = false, this.iconLimit});

  /// Short name shown in the compact format grid and format list.
  String get shortLabel => switch (this) {
    .jxl => 'JXL',
    .exr => 'EXR',
    _ => label,
  };

  /// Whether complete animation frames can be stored.
  bool get animation => this == gif || this == apng || this == webp;

  /// Whether a still image is encoded by a pure Dart worker.
  bool get portable => switch (this) {
    .gif || .apng || .bmp || .tga || .exr || .psd || .psb || .xcf || .focale => true,
    _ => false,
  };

  /// Whether the output is a vector document.
  bool get vector => this == svg || this == svgz || this == fvector;
}

/// Canonical source extensions and labels for file selection and public URLs.
final Map<String, String> inputFormats = {
  for (final OutputFormat format in OutputFormat.values) format.name: format.shortLabel,
  'ai': 'AI (PDF)',
  'raw': 'RAW',
};

/// Additional filename extensions understood by the same signature detectors.
const List<String> inputAliases = [...rawExtensions, 'jpeg', 'heif', 'tif', 'xcf.gz', 'xcf.bz2', 'xcf.xz'];

/// Camera containers often start with a TIFF signature, so identify them before sniffing.
const Set<String> rawExtensions = {
  '3fr',
  'ari',
  'arw',
  'bay',
  'bmq',
  'cap',
  'cine',
  'cr2',
  'cr3',
  'crw',
  'cs1',
  'dc2',
  'dcr',
  'dng',
  'erf',
  'fff',
  'iiq',
  'k25',
  'kdc',
  'mdc',
  'mef',
  'mos',
  'mrw',
  'nef',
  'nrw',
  'orf',
  'pef',
  'ptx',
  'pxn',
  'qtk',
  'raf',
  'rdc',
  'rw2',
  'rwl',
  'sr2',
  'srf',
  'srw',
  'sti',
  'x3f',
};

/// A camera-specific extension takes priority over an embedded TIFF preview.
bool isCameraFile(String name) {
  final String suffix = name.split('.').last.toLowerCase();
  return name.contains('.') && (suffix == 'raw' || rawExtensions.contains(suffix));
}
