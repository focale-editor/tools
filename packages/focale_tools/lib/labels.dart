import 'package:focale_tools/i18n/strings.g.dart';
import 'package:intl/intl.dart';

/// Uses the calling application's locale without a second global language setting.
extension ImageMessages on BaseTranslations {
  /// Common image controls and file warnings.
  AppLocalizations$images$en get images => AppLocaleUtils.parse($meta.locale.languageTag).translations.images;

  /// Shows the file size using the same binary units as the upload limits.
  String fileSize(int bytes) {
    final bool small = bytes < 1048576;
    final String value = NumberFormat('0.0', $meta.locale.languageTag).format(bytes / (small ? 1024 : 1048576));
    return small ? images.small(value: value) : images.size(value: value);
  }
}
