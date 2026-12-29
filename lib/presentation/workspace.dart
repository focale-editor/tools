import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:focale_booklet/application/session.dart';
import 'package:focale_booklet/i18n/strings.g.dart';
import 'package:focale_booklet/presentation/preview.dart';
import 'package:focale_booklet/presentation/settings.dart';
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
    return ColoredBox(
      color: theme.colors.background,
      child: DefaultTextStyle(
        style: theme.typography.body.sm.copyWith(color: theme.colors.foreground),
        child: LayoutBuilder(
          builder: (context, bounds) {
            if (file.info == null) {
              return Center(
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
              );
            }
            final Widget preview = Preview(file: file);
            final bool pages = ref.watch(settingsProvider).view == ViewMode.pages;
            const Widget settings = PrintSettings();
            return bounds.maxWidth >= 764
                ? Row(
                    crossAxisAlignment: .stretch,
                    children: [
                      Expanded(child: preview),
                      SizedBox(width: 384, child: settings),
                    ],
                  )
                : Column(
                    crossAxisAlignment: .stretch,
                    children: [
                      if (pages)
                        ConstrainedBox(
                          constraints: BoxConstraints(maxHeight: (bounds.maxHeight - 260).clamp(0, bounds.maxHeight)),
                          child: preview,
                        )
                      else
                        SizedBox(height: (235 + bounds.maxWidth * 0.62).clamp(422, 580), child: preview),
                      const Expanded(child: settings),
                    ],
                  );
          },
        ),
      ),
    );
  }
}
