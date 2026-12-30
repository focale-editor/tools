import 'package:focale_booklet/domain/booklet.dart';

/// One ordered input in a book. File identifiers are local to the worker.
typedef Section = ({int id, String range});

/// Resolves a comma-separated selection, with +N for inserted blank pages.
///
/// The empty string includes every source page. Order and repetitions matter.
List<int?> selectPages(String text, int count) {
  if (count < 1 || count > maxPages || text.length > 8192) throw const FormatException('Invalid page count.');
  if (text.trim().isEmpty) return List.generate(count, (i) => i + 1);
  final RegExp item = RegExp(r'^(\+)?(\d+)(?:\s*[-–]\s*(\d+))?$');
  final List<int?> result = [];
  for (final String part in text.split(',')) {
    final RegExpMatch? match = item.firstMatch(part.trim());
    if (match == null) throw const FormatException('Invalid page list.');
    final bool blanks = match[1] != null;
    final int start = int.parse(match[2]!);
    final int end = match[3] == null ? start : int.parse(match[3]!);
    if (start < 1 || (blanks ? match[3] != null : end < start || end > count)) {
      throw const FormatException('Invalid range.');
    }
    final int length = blanks ? start : end - start + 1;
    if (length > maxPages - result.length) throw const FormatException('Too many pages.');
    for (int i = 0; i < length; i++) {
      result.add(blanks ? null : start + i);
    }
  }
  return result;
}
