part 'imposition.dart';

/// Source file limit checked before reading the file into memory.
const int maxBytes = 64 * 1024 * 1024;

/// Maximum number of input pages.
const int maxPages = 1000;

/// Physical paper sizes in landscape orientation, in millimetres.
enum Paper {
  /// A3 folded to A4.
  a3('A3', 420, 297, 'A4'),

  /// A4 folded to A5.
  a4('A4', 297, 210, 'A5'),

  /// A5 folded to A6.
  a5('A5', 210, 148, 'A6'),

  /// A6 paper.
  a6('A6', 148, 105, 'A7'),

  /// A7 paper.
  a7('A7', 105, 74, 'A8'),

  /// A8 paper.
  a8('A8', 74, 52, 'A9'),

  /// A9 paper.
  a9('A9', 52, 37, 'A10'),

  /// A10 paper.
  a10('A10', 37, 26, ''),

  /// North American legal paper.
  legal('Legal', 355.6, 215.9, 'Half Legal'),

  /// Tabloid folds to Letter.
  tabloid('Tabloid', 431.8, 279.4, 'Letter'),

  /// US Letter folded in half.
  letter('Letter', 279.4, 215.9, 'Half Letter'),

  /// Dimensions supplied by the user.
  custom('', 0, 0, '');

  /// Printed sheet label.
  final String label;

  /// Long edge in millimetres.
  final double width;

  /// Short edge in millimetres.
  final double height;

  /// Approximate folded size.
  final String folded;

  const Paper(this.label, this.width, this.height, this.folded);
}

/// Physical layout of one side of the printer sheet.
enum Imposition {
  /// One folded strip per sheet.
  two(2, 1),

  /// Two strips stacked on a portrait sheet.
  four(2, 2),

  /// Four strips, two across and two down.
  eight(4, 2),

  /// A single-sided eight-page slit-and-fold zine.
  zine(4, 2);

  /// Number of page slots across.
  final int columns;

  /// Number of rows of slots.
  final int rows;

  const Imposition(this.columns, this.rows);
}

/// Subset to send to the printer.
enum Output {
  /// Interleaved front and back faces.
  duplex,

  /// First pass through a simplex printer.
  fronts,

  /// Second pass through a simplex printer.
  backs,
}

/// Immutable folding, paper and print choices shared with the PDF worker.
final class Layout {
  /// Sheet preset.
  final Paper paper;

  /// Custom landscape width in millimetres.
  final int customWidth;

  /// Custom landscape height in millimetres.
  final int customHeight;

  /// Space left on every edge of each half, in millimetres.
  final int margin;

  /// Maximum sheets per signature, or zero to fold the whole stack together.
  final int signature;

  /// Place the front cover on the left.
  final bool rightBound;

  /// Draw small ticks on the fold.
  final bool marks;

  /// Save the second pass in reverse sheet order.
  final bool reverse;

  /// Correct an upside-down second pass.
  final bool rotate;

  /// Arrangement on the physical sheet.
  final Imposition mode;

  /// Redistribute a short final signature across the stack.
  final bool balanced;

  /// Use a separate inside margin.
  final bool independent;

  /// Inside margin in millimetres.
  final int gutter;

  /// Percentage of the fitted size.
  final int scale;

  /// Horizontal adjustment in millimetres, positive to the right.
  final int offsetX;

  /// Vertical adjustment in millimetres, positive down.
  final int offsetY;

  /// Additional clockwise rotation of the artwork in degrees.
  final int rotation;

  /// Paper thickness in micrometres per nested strip.
  final int creep;

  /// Equally spaced sewing positions on each crease.
  final int holes;

  /// Print logical page numbers below the artwork.
  final bool numbered;

  /// Start every signature on fresh paper for ZIP export.
  final bool split;

  /// Defaults to a single left-bound booklet on A4 paper.
  const Layout({
    this.paper = Paper.a4,
    this.customWidth = 297,
    this.customHeight = 210,
    this.margin = 5,
    this.signature = 0,
    this.rightBound = false,
    this.marks = false,
    this.reverse = false,
    this.mode = .two,
    this.balanced = false,
    this.independent = false,
    this.gutter = 5,
    this.scale = 100,
    this.offsetX = 0,
    this.offsetY = 0,
    this.rotation = 0,
    this.creep = 0,
    this.holes = 0,
    this.numbered = false,
    this.split = false,
    this.rotate = false,
  });

  /// Landscape width before imposition.
  double get width => paper == Paper.custom ? customWidth.toDouble() : paper.width;

  /// Landscape height before imposition.
  double get height => paper == Paper.custom ? customHeight.toDouble() : paper.height;

  /// Printed sheet width, including the portrait four-up arrangement.
  double get sheetWidth => mode == Imposition.four ? height : width;

  /// Printed sheet height.
  double get sheetHeight => mode == Imposition.four ? width : height;

  /// Final page width after trimming and folding.
  double get pageWidth => sheetWidth / mode.columns;

  /// Final page height after trimming and folding.
  double get pageHeight => sheetHeight / mode.rows;

  /// Horizontal inset by the spine follows the other margins unless overridden.
  int get inside => independent ? gutter : margin;

  /// Zines use only one side and never share a sheet.
  bool get zine => mode == Imposition.zine;

  /// Physical sheets per pass before optional per-signature packing.
  int get strips => mode.columns * mode.rows ~/ 2;

  /// A test print fills one physical sheet.
  int get proofPages => zine ? 8 : strips * 4;

  /// Rejects unusable geometry and excessive settings from saved preferences.
  bool get valid =>
      (paper != Paper.custom || (width >= height && width <= 1000 && height >= 50)) &&
      margin >= 0 &&
      inside >= 0 &&
      margin + inside < pageWidth &&
      2 * margin < pageHeight &&
      signature >= 0 &&
      signature <= maxPages ~/ 4 &&
      scale >= 10 &&
      scale <= 300 &&
      offsetX.abs() < pageWidth &&
      offsetY.abs() < pageHeight &&
      [0, 90, 180, 270].contains(rotation) &&
      (holes == 0 || (holes >= 2 && holes <= 12)) &&
      creep >= 0 &&
      creep <= 1000;

  /// Whether this choice changes the simple defaults.
  bool get customized =>
      independent ||
      offsetX != 0 ||
      offsetY != 0 ||
      rotation != 0 ||
      scale != 100 ||
      numbered ||
      rightBound ||
      marks ||
      (!zine && (holes != 0 || creep != 0 || balanced || split));

  /// Computes the same print order in the workspace and PDF worker.
  List<Face> faces(int pages, {Output output = Output.duplex}) => _impose(this, pages, output);

  /// Updates selected options without changing the open document.
  Layout copyWith({
    Paper? paper,
    int? customWidth,
    int? customHeight,
    int? margin,
    int? signature,
    bool? rightBound,
    bool? marks,
    bool? reverse,
    Imposition? mode,
    bool? balanced,
    bool? independent,
    int? gutter,
    int? scale,
    int? offsetX,
    int? offsetY,
    int? rotation,
    int? creep,
    int? holes,
    bool? numbered,
    bool? split,
    bool? rotate,
  }) => Layout(
    paper: paper ?? this.paper,
    customWidth: customWidth ?? this.customWidth,
    customHeight: customHeight ?? this.customHeight,
    margin: margin ?? this.margin,
    signature: signature ?? this.signature,
    rightBound: rightBound ?? this.rightBound,
    marks: marks ?? this.marks,
    reverse: reverse ?? this.reverse,
    mode: mode ?? this.mode,
    balanced: balanced ?? this.balanced,
    independent: independent ?? this.independent,
    gutter: gutter ?? this.gutter,
    scale: scale ?? this.scale,
    offsetX: offsetX ?? this.offsetX,
    offsetY: offsetY ?? this.offsetY,
    rotation: rotation ?? this.rotation,
    creep: creep ?? this.creep,
    holes: holes ?? this.holes,
    numbered: numbered ?? this.numbered,
    split: split ?? this.split,
    rotate: rotate ?? this.rotate,
  );

  /// Encodes the worker message without depending on Flutter.
  Map<String, Object> toMap() => {
    'paper': paper.name,
    'width': customWidth,
    'height': customHeight,
    'margin': margin,
    'signature': signature,
    'rightBound': rightBound,
    'marks': marks,
    'reverse': reverse,
    'mode': mode.name,
    'balanced': balanced,
    'independent': independent,
    'gutter': gutter,
    'scale': scale,
    'offsetX': offsetX,
    'offsetY': offsetY,
    'rotation': rotation,
    'creep': creep,
    'holes': holes,
    'numbered': numbered,
    'split': split,
    'rotate': rotate,
  };

  /// Restores the same plan in the worker.
  factory Layout.fromMap(Map<Object?, Object?> data) => Layout(
    paper: Paper.values.byName(data['paper'] as String),
    customWidth: data['width'] as int,
    customHeight: data['height'] as int,
    margin: data['margin'] as int,
    signature: data['signature'] as int,
    rightBound: data['rightBound'] as bool,
    marks: data['marks'] as bool,
    reverse: data['reverse'] as bool,
    mode: Imposition.values.byName(data['mode'] as String),
    balanced: data['balanced'] as bool,
    independent: data['independent'] as bool,
    gutter: data['gutter'] as int,
    scale: data['scale'] as int,
    offsetX: data['offsetX'] as int,
    offsetY: data['offsetY'] as int,
    rotation: data['rotation'] as int,
    creep: data['creep'] as int,
    holes: data['holes'] as int,
    numbered: data['numbered'] as bool,
    split: data['split'] as bool,
    rotate: data['rotate'] as bool,
  );
}
