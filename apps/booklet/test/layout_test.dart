import 'package:focale_booklet/domain/booklet.dart';
import 'package:test/test.dart';

/// Gets all visible slots in physical printing order.
List<int?> slots(List<Face> faces) => [
  for (final Face face in faces)
    for (final Cell cell in face.cells) cell.number,
];

void main() {
  test('an eight-page booklet starts with the back cover and cover', () {
    expect(slots(const Layout().faces(8)), [8, 1, 2, 7, 6, 3, 4, 5]);
    expect(slots(const Layout(rightBound: true).faces(8)), [1, 8, 7, 2, 3, 6, 5, 4]);
  });

  test('a short last signature is padded only at its end', () {
    final List<Face> faces = const Layout(signature: 2).faces(13);
    expect(slots(faces), [8, 1, 2, 7, 6, 3, 4, 5, null, 9, 10, null, null, 11, 12, 13]);
    expect(faces.map((face) => face.signature), [1, 1, 1, 1, 2, 2, 2, 2]);
    expect(slots(const Layout(signature: 2).faces(9)), [8, 1, 2, 7, 6, 3, 4, 5, null, 9, null, null]);
  });

  test('manual duplex can reverse the order of the second pass across signatures', () {
    const Layout layout = Layout(reverse: true, signature: 2);
    expect(slots(layout.faces(12, output: .fronts)), [8, 1, 6, 3, 12, 9]);
    expect(slots(layout.faces(12, output: .backs)), [10, 11, 4, 5, 2, 7]);
    expect(slots(layout.faces(12)), [8, 1, 2, 7, 6, 3, 4, 5, 12, 9, 10, 11]);
  });

  test('every page is placed exactly once across all document lengths', () {
    for (int count = 1; count <= maxPages; count++) {
      final Layout layout = Layout(signature: count % 13, rightBound: count.isOdd);
      final List<Face> faces = layout.faces(count);
      final List<int> ordered = slots(faces).whereType<int>().toList()..sort();
      expect(faces.length, 2 * ((count + 3) ~/ 4));
      expect(ordered, List.generate(count, (index) => index + 1));
    }
  });

  test('paper geometry, unprintable margins and page limits', () {
    const Layout layout = Layout(
      paper: .custom,
      customWidth: 340,
      customHeight: 240,
      marks: true,
      rotate: true,
      reverse: true,
    );
    expect(Layout.fromMap(layout.toMap()).toMap(), layout.toMap());
    expect(layout.copyWith(customHeight: 400).valid, isFalse);
    expect(layout.copyWith(customWidth: 1001).valid, isFalse);
    expect(layout.copyWith(margin: 85).valid, isFalse);
    expect(layout.copyWith(margin: -1).valid, isFalse);
    expect(() => layout.faces(0), throwsFormatException);
    expect(() => layout.faces(maxPages + 1), throwsFormatException);
  });
}
