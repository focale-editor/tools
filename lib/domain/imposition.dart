part of 'booklet.dart';

/// One position on the sheet. Unused strips are cut away. Other positions
/// with a null number are blank pages that stay in the book.
typedef Cell = ({int? number, int signature, int depth, bool inverted, bool unused});

/// An output side in physical row order starting at the top left.
final class Face {
  /// Grid positions including blank or unused cells.
  final List<Cell> cells;

  /// Whether the sheet has been turned over.
  final bool back;

  /// Creates an immutable side.
  Face(Iterable<Cell> cells, {this.back = false}) : cells = List.unmodifiable(cells);

  /// First logical page on a two-up side.
  int? get left => cells.first.number;

  /// Second logical page on a two-up side.
  int? get right => cells.length > 1 ? cells[1].number : null;

  /// The signature identifier used when separating print jobs.
  int get signature => cells.first.signature;
}

/// Returns a slot even if the original book ends before this position.
Cell _cell(int n, int pages, int signature, int depth, {bool inverted = false}) =>
    (number: n > 0 && n <= pages ? n : null, signature: signature, depth: depth, inverted: inverted, unused: n == 0);

/// Groups the folded strips before fitting them to the printer paper.
List<int> signatureSizes(int pages, Layout layout) {
  if (pages < 1 || pages > maxPages || !layout.valid) throw const FormatException('Invalid booklet dimensions.');
  if (layout.zine) return List.filled((pages + 7) ~/ 8, 1);
  final int total = (pages + 3) ~/ 4;
  final int limit = layout.signature == 0 ? total : layout.signature;
  final int count = (total + limit - 1) ~/ limit;
  return [
    for (int i = 0; i < count; i++)
      if (layout.balanced)
        total ~/ count + (i < total % count ? 1 : 0)
      else if (i == count - 1)
        total - i * limit
      else
        limit,
  ];
}

/// Places folded pairs together. The reverse side mirrors the physical
/// columns so each pair stays on its own strip when the sheet is cut.
List<Face> _impose(Layout layout, int pages, Output output) {
  final List<int> sizes = signatureSizes(pages, layout);
  if (layout.zine) {
    if (output == Output.backs) return [];
    return [
      for (int z = 0; z < sizes.length; z++)
        Face([
          for (final int n in layout.rightBound ? [2, 3, 4, 5, 1, 8, 7, 6] : [5, 4, 3, 2, 6, 7, 8, 1])
            _cell(8 * z + n, pages, z + 1, 0, inverted: n >= 2 && n <= 5),
        ]),
    ];
  }
  final List<Face> result = [];
  final List<({int low, int high, int depth, int signature})> strips = [];
  final int across = layout.mode.columns ~/ 2;

  /// Packs a sheet or the incomplete final sheet of a separate print job.
  void flush() {
    for (final bool back in [false, true]) {
      if (back && output == Output.fronts || !back && output == Output.backs) continue;
      final List<Cell> cells = [];
      for (int i = 0; i < layout.strips; i++) {
        final int index = back ? (i ~/ across + 1) * across - 1 - i % across : i;
        if (index >= strips.length) {
          cells.addAll(List.filled(2, _cell(0, pages, strips.last.signature, 0)));
          continue;
        }
        final strip = strips[index];
        final int a = back ? strip.low + 1 : strip.high;
        final int b = back ? strip.high - 1 : strip.low;
        for (final int n in layout.rightBound ? [b, a] : [a, b]) {
          cells.add(_cell(n, pages, strip.signature, strip.depth));
        }
      }
      result.add(Face(cells, back: back));
    }
    strips.clear();
  }

  int start = 0;
  for (final (int group, int count) in sizes.indexed) {
    for (int i = 0; i < count; i++) {
      strips.add((low: start + 2 * i + 1, high: start + 4 * count - 2 * i, depth: i, signature: group + 1));
      if (strips.length == layout.strips) flush();
    }
    if (layout.split && strips.isNotEmpty) flush();
    start += 4 * count;
  }
  if (strips.isNotEmpty) flush();
  return output == Output.backs && layout.reverse ? result.reversed.toList() : result;
}

/// Reading order from closed front cover to back cover, including padding.
List<Face> readingOrder(int pages, Layout layout) {
  final List<int> sizes = signatureSizes(pages, layout);
  final List<Face> spreads = [];
  int position = 0;
  Cell? left;
  for (final (int index, int count) in sizes.indexed) {
    final int length = layout.zine ? 8 : count * 4;
    for (int i = 0; i < length; i++) {
      final int depth = layout.zine ? 0 : (i < length ~/ 2 ? i : length - 1 - i) ~/ 2;
      final Cell current = _cell(++position, pages, index + 1, depth);
      // A folded zine has a separate cover on each sheet. Bound signatures
      // meet in a continuous spread across their last and first pages.
      if ((i == 0 && (index == 0 || layout.zine)) || (i == length - 1 && (index == sizes.length - 1 || layout.zine))) {
        spreads.add(Face([current]));
      } else if (left == null) {
        left = current;
      } else {
        spreads.add(Face(layout.rightBound ? [current, left] : [left, current]));
        left = null;
      }
    }
  }
  return spreads;
}
