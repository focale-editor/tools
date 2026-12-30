import 'package:flutter_test/flutter_test.dart';
import 'package:focale_tools/files.dart';
import 'package:focale_tools/i18n/strings.g.dart';
import 'package:focale_tools/labels.dart';

void main() {
  test('shared image labels and units follow the caller without changing locale', () {
    final labels = AppLocale.fr.translations;
    expect(labels.images.add, 'Ajouter');
    expect(labels.fileSize(1024), '1,0 Kio');
    expect(labels.fileSize(1024 * 1024), '1,0 Mio');
    expect(AppLocale.en.translations.fileSize(1024), '1.0 KiB');
    expect(AppLocale.zhHans.translations.images.save, isNot(AppLocale.zhHant.translations.images.save));
  });

  test('export names are local, safe and case-insensitively unique', () {
    final Set<String> used = {};
    expect(outputName('../icons/photo.webp', 'png', used), 'photo.png');
    expect(outputName(r'C:\Pictures\PHOTO.jpg', 'png', used), 'PHOTO (2).png');
    expect(outputName('.png', 'png', used), 'image.png');
  });
}
