import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:focale_booklet/application/session.dart';
import 'package:focale_booklet/i18n/strings.g.dart';
import 'package:focale_booklet/presentation/preview.dart';
import 'package:focale_booklet/presentation/settings.dart';
import 'package:focale_tools/workspace.dart';
import 'package:forui/forui.dart';

/// Adapts the embedded workspace to the available host width.
class Workspace extends ConsumerWidget {
  /// Creates the in-page workspace.
  const Workspace({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Source? file = ref.watch(sourceProvider);
    if (file == null) return const SizedBox.shrink();
    final FThemeData theme = context.theme;
    if (file.info == null) {
      return ToolWorkspace(
        preview: Center(
          child: Padding(
            padding: const .all(24),
            child: Column(
              mainAxisSize: .min,
              children: [
                if (file.failed || file.lost) ...[
                  Icon(FLucideIcons.fileWarning, size: 36, color: theme.colors.primary),
                  const SizedBox(height: 16),
                  Text(file.lost ? t.booklet.lost : t.booklet.failed, textAlign: .center),
                ] else
                  const FCircularProgress(),
                const SizedBox(height: 20),
                FButton(
                  variant: .outline,
                  mainAxisSize: .min,
                  onPress: ref.read(sourceProvider.notifier).close,
                  child: Text(t.booklet.close),
                ),
              ],
            ),
          ),
        ),
      );
    }
    final bool pages = ref.watch(settingsProvider).view == ViewMode.pages;
    return ToolWorkspace(
      preview: Preview(file: file),
      settings: const PrintSettings(),
      shrinkPreview: pages,
      previewHeight: (bounds) =>
          pages ? (bounds.maxHeight - 260).clamp(0, bounds.maxHeight) : (235 + bounds.maxWidth * 0.62).clamp(422, 580),
    );
  }
}
