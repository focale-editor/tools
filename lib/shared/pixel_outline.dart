import 'dart:math' as math;
import 'dart:typed_data';

import 'unsigned_int32.dart';

/// Stitches the exposed sides of covered pixels into closed outline loops.
///
/// A caller first counts the edges of every covered pixel with [edgesOf],
/// then creates a tracer for that count, [add]s the same pixels and reads
/// the [contours]. Sides are a bitmask: 1 top, 2 right, 4 bottom, 8 left, each
/// set where the pixel faces an uncovered one.
final class PixelOutlineTracer {
  /// Leftmost pixel column of the traced window.
  final int _left;

  /// Topmost pixel row of the traced window.
  final int _top;

  /// Corners in one row of the window, one more than its pixels.
  final int _stride;

  /// Outgoing edges of every corner that has one.
  final _CornerTable _outgoing;

  /// Creates a tracer for [edges] edges of pixels within the window from
  /// ([left], [top]) inclusive to ([right], [bottom]) exclusive.
  factory PixelOutlineTracer({
    required int left,
    required int top,
    required int right,
    required int bottom,
    required int edges,
  }) {
    if (right < left || bottom < top || edges < 0 || edges > 0x1000000) {
      throw ArgumentError('Invalid tracing window or edge count.');
    }
    final int stride = right - left + 1;
    return PixelOutlineTracer._(left, top, stride, _CornerTable(edges, cornerSpace: stride * (bottom - top + 1)));
  }

  /// Creates a tracer over an already sized corner table.
  PixelOutlineTracer._(this._left, this._top, this._stride, this._outgoing);

  /// Number of edges the exposed [sides] of one pixel contribute.
  static int edgesOf(int sides) => (sides & 1) + (sides >> 1 & 1) + (sides >> 2 & 1) + (sides >> 3);

  /// Bytes held by this tracer before [contours] are produced.
  int get bytes => _outgoing.bytes;

  /// Records the exposed [sides] of covered pixel ([x], [y]).
  ///
  /// Each side contributes one edge, oriented so the covered pixels stay on
  /// the same hand all the way round. That consistent winding is what lets
  /// [contours] close each loop without any geometry, and what winds holes
  /// opposite to the outline enclosing them.
  void add(int x, int y, int sides) {
    final int corner = (y - _top) * _stride + x - _left;
    if (sides & 1 != 0) {
      _outgoing.add(corner, corner + 1);
    }
    if (sides & 2 != 0) {
      _outgoing.add(corner + 1, corner + 1 + _stride);
    }
    if (sides & 4 != 0) {
      _outgoing.add(corner + 1 + _stride, corner + _stride);
    }
    if (sides & 8 != 0) {
      _outgoing.add(corner + _stride, corner);
    }
  }

  /// The recorded boundary as closed loops of pixel-grid corners.
  ///
  /// Each loop lists only the corners where the boundary turns and omits the
  /// final corner back to its start, which `Path.close()` supplies. Loops
  /// start from corners in the order they first gained an edge. Reading the
  /// loops consumes the edges, so it happens once.
  List<List<T>> contours<T>(T Function(double x, double y) point) {
    final List<List<T>> loops = [];
    for (int index = 0; index < _outgoing.cornerCount; index++) {
      final int start = _outgoing.cornerAt(index);
      while (_outgoing.hasOutgoing(start)) {
        loops.add(_walkLoop(start, point));
      }
    }
    return loops;
  }

  /// Follows edges from [start] until the loop closes, returning its corners.
  List<T> _walkLoop<T>(int start, T Function(double x, double y) point) {
    T cornerOffset(int corner) => point((_left + corner % _stride).toDouble(), (_top + corner ~/ _stride).toDouble());

    final List<T> corners = [cornerOffset(start)];
    int current = start;
    // Step of the segment just drawn, ±1 along a row or ±stride along a
    // column, so a straight run collapses into one line instead of one per
    // pixel without dividing out coordinates at every edge.
    int lastStep = 0;
    int pending = -1;
    while (true) {
      final int next = _outgoing.removeLast(current);
      final int step = next - current;
      if (pending >= 0 && step != lastStep) {
        corners.add(cornerOffset(pending));
      }
      pending = next;
      lastStep = step;
      current = next;
      if (current == start) {
        return corners;
      }
    }
  }
}

/// The outgoing boundary edges of every pixel-grid corner, in flat arrays.
///
/// A corner starts at most two boundary edges: two only where two covered
/// pixels touch diagonally, so no map entry and growable list per corner is
/// needed. Where edges are dense among the corners, as along a speckled
/// selection, each corner is its own slot; otherwise, as along a large smooth
/// one, an open-addressed table sized from the edge count avoids an array over
/// every corner.
final class _CornerTable {
  /// Marks an unused slot.
  static const int _empty = -1;

  /// Log2 of the slot count, or zero when every corner is its own slot.
  final int _bits;

  /// Corner held by each slot, or [_empty].
  ///
  /// Doubles store integer corners exactly within supported document bounds,
  /// including indices above 32 bits, and are available in JavaScript.
  final Float64List _corners;

  /// First and second outgoing edge targets of each slot's corner.
  final Float64List _targets;

  /// Outgoing edges still unwalked at each slot's corner.
  final Uint8List _counts;

  /// Slots in the order their corner first gained an edge.
  final Int32List _order;

  /// Number of corners in [_order].
  int cornerCount = 0;

  /// Creates a table for [edges] boundary edges among [cornerSpace] corners.
  factory _CornerTable(int edges, {required int cornerSpace}) {
    if (cornerSpace <= edges * 4) {
      return _CornerTable._(0, cornerSpace, math.max(1, edges));
    }
    int bits = 4;
    while ((1 << bits) < edges * 2) {
      bits++;
    }
    return _CornerTable._(bits, 1 << bits, math.max(1, edges));
  }

  /// Allocates [slots] slots and room for [corners] corners.
  _CornerTable._(this._bits, int slots, int corners)
    : _corners = Float64List(slots)..fillRange(0, slots, _empty.toDouble()),
      _targets = Float64List(slots * 2),
      _counts = Uint8List(slots),
      _order = Int32List(corners);

  /// Bytes held by this table.
  int get bytes => _corners.lengthInBytes + _targets.lengthInBytes + _counts.lengthInBytes + _order.lengthInBytes;

  /// The corner that gained its first edge [index]th.
  int cornerAt(int index) => _corners[_order[index]].toInt();

  /// The slot of [corner], claiming a free one when [claim] is set, or -1.
  int _slot(int corner, {required bool claim}) {
    final int mask = (1 << _bits) - 1;
    int slot = corner;
    if (_bits != 0) {
      // Fold both words before exact 32-bit multiplication: JavaScript cannot
      // represent the previous 64-bit hash, and corner indices can exceed 32 bits.
      final int folded = (corner & 0xffffffff) ^ (corner ~/ 0x100000000);
      slot = (multiplyUint32(folded, 0x9e3779b9) >>> (32 - _bits)) & mask;
    }
    while (true) {
      final int held = _corners[slot].toInt();
      if (held == corner) {
        return slot;
      }
      if (held == _empty) {
        if (!claim) {
          return -1;
        }
        _corners[slot] = corner.toDouble();
        _order[cornerCount++] = slot;
        return slot;
      }
      slot = (slot + 1) & mask;
    }
  }

  /// Records an edge from corner [from] to corner [to].
  void add(int from, int to) {
    final int slot = _slot(from, claim: true);
    _targets[slot * 2 + _counts[slot]++] = to.toDouble();
  }

  /// Whether [corner] still has an unwalked outgoing edge.
  bool hasOutgoing(int corner) {
    final int slot = _slot(corner, claim: false);
    return slot >= 0 && _counts[slot] > 0;
  }

  /// Takes the most recently added unwalked edge leaving [corner].
  int removeLast(int corner) {
    final int slot = _slot(corner, claim: false);
    return _targets[slot * 2 + --_counts[slot]].toInt();
  }
}
