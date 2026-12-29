import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:focale_booklet/application/documents.dart';
import 'package:focale_booklet/domain/booklet.dart';

export 'package:focale_booklet/application/documents.dart';

/// Initial paper from an explicit localized preset, if any.
final paperProvider = Provider<Paper?>((ref) => null);

/// Only reusable print preferences persist. Documents and ranges are never saved.
typedef Preferences = ({Layout layout, bool manual});

/// Storage hooks for browser and tests.
typedef Storage = ({Preferences? Function() load, void Function(Preferences? value) save});

/// Optional when browser storage is unavailable.
final storageProvider = Provider<Storage?>((ref) => null);

/// The three ways to inspect a document.
enum ViewMode {
  /// Physical sheet order.
  sheets,

  /// Folded spreads in reading order.
  reading,

  /// Original PDFs and their page selections.
  pages,
}

/// Physical layout plus the selected face and printer mode.
typedef Settings = ({Layout layout, int index, bool manual, bool proof, ViewMode view});

/// Shared settings for preview, navigation and downloads.
final settingsProvider = NotifierProvider<SettingsController, Settings>(SettingsController.new);

/// Keeps document-specific navigation independent from saved printer settings.
class SettingsController extends Notifier<Settings> {
  @override
  Settings build() {
    final Preferences? saved = ref.read(storageProvider)?.load();
    final Paper? preset = ref.watch(paperProvider);
    final Layout base = saved?.layout ?? const Layout();
    final Layout proposed = preset == null ? base : base.copyWith(paper: preset, mode: .two);
    final Layout layout = proposed.valid ? proposed : Layout(paper: preset ?? Paper.a4);
    ref.listen(sourceProvider, (prev, next) {
      if (next == null) {
        ref.invalidateSelf();
      } else if (!next.loading &&
          next.parts.isNotEmpty &&
          (prev?.loading == true || prev?.parts.length != next.parts.length)) {
        update(index: 0, proof: false, view: next.parts.length > 1 || next.failed ? ViewMode.pages : ViewMode.sheets);
      }
    });
    final Source? initial = ref.read(sourceProvider);
    return (
      layout: layout,
      index: 0,
      manual: saved?.manual ?? false,
      proof: false,
      view: (initial?.parts.length ?? 0) > 1 ? ViewMode.pages : ViewMode.sheets,
    );
  }

  /// Stores valid layout choices and keeps manual corrections out of automatic jobs.
  void update({Layout? layout, int? index, bool? manual, bool? proof, ViewMode? view}) {
    final bool leavingProof = state.proof && proof == false;
    final Layout requested = layout ?? state.layout;
    final Layout next = manual == false ? requested.copyWith(reverse: false, rotate: false) : requested;
    final bool reset =
        proof != null || view != null || next.mode != state.layout.mode || next.split != state.layout.split;
    state = (
      layout: next,
      index: reset ? 0 : index ?? state.index,
      manual: manual ?? state.manual,
      proof: proof ?? state.proof,
      view: proof == true ? ViewMode.sheets : view ?? state.view,
    );
    if ((layout != null || manual != null || leavingProof) && next.valid && !state.proof) {
      ref.read(storageProvider)?.save((layout: next, manual: state.manual));
    }
  }

  /// Restores defaults while respecting an explicit paper preset.
  void reset() {
    ref.read(storageProvider)?.save(null);
    state = (
      layout: Layout(paper: ref.read(paperProvider) ?? Paper.a4),
      index: 0,
      manual: false,
      proof: false,
      view: state.view,
    );
  }
}

/// One shared plan for the controls, viewer and download action.
class Plan {
  /// Selected layout and print settings.
  final Settings settings;

  /// Open files in reading order.
  final Source source;

  /// Computes ordered sides only once per settings change.
  Plan(this.settings, this.source);

  /// Size of the calibration document for the current imposition.
  int get count => settings.proof ? layout.proofPages : source.pages.length;

  /// Current sheet and folding choices.
  Layout get layout =>
      settings.proof ? settings.layout.copyWith(signature: 0, split: false, numbered: false) : settings.layout;

  /// Whether previews and downloads can be generated.
  bool get valid => layout.valid && (settings.proof || source.valid) && !source.loading;

  /// Folded spread or print preview.
  bool get reading => settings.view == ViewMode.reading;

  /// Separate simplex passes are not applicable to zines.
  bool get manual => settings.manual && !layout.zine;

  /// Number of logical signatures.
  int get groups => valid ? signatureSizes(count, layout).length : 0;

  /// A size difference of a single strip is already as even as possible.
  bool get canBalance {
    if (!valid || layout.zine || layout.signature == 0) return false;
    final int last = ((count + 3) ~/ 4) % layout.signature;
    return last != 0 && last < layout.signature - 1;
  }

  /// Separate signatures only when there is more than one.
  bool get zip => !layout.zine && layout.split && groups > 1 && !settings.proof;

  /// All sides in the selected order.
  late final List<Face> faces = !valid
      ? []
      : reading
      ? readingOrder(count, layout)
      : layout.faces(count);

  /// Clamp navigation after shortening the selection.
  int get index => faces.isEmpty ? 0 : settings.index.clamp(0, faces.length - 1);

  /// Reverse-pass ordering applies only to passes with several sheets.
  bool get multipleSheets {
    if (zip) return signatureSizes(count, layout).first > layout.strips;
    return count > layout.proofPages;
  }

  /// Number of sides per physical sheet, or one per reading spread.
  int get sides => reading || layout.zine ? 1 : 2;

  /// Maps the active preview to a worker request.
  Job get job =>
      (layout: layout, sections: source.sections, proof: settings.proof, manual: manual, reading: reading, zip: zip);
}

/// Rebuilds the plan when either the pages or the layout change.
final planProvider = Provider<Plan?>((ref) {
  final Source? source = ref.watch(sourceProvider);
  return source?.info == null ? null : Plan(ref.watch(settingsProvider), source!);
});

/// The same PDF would fail again, so show the error instead of rendering in a loop.
Duration? _never(int count, Object error) => null;

/// Coalesces rapid page changes and drops superseded previews.
final previewProvider = FutureProvider.autoDispose<Uint8List?>((ref) async {
  final Plan? plan = ref.watch(planProvider);
  if (plan == null || !plan.valid) return null;
  await Future<void>.delayed(const Duration(milliseconds: 120));
  if (!ref.mounted) return null;
  return ref.read(hostProvider).preview(plan.job, plan.index);
}, retry: _never);

/// Fetches only the visible row of source thumbnails.
final thumbnailsProvider = FutureProvider.autoDispose.family<Uint8List, (int, int)>(
  (ref, key) => ref.read(hostProvider).thumbnails(key.$1, key.$2),
  retry: _never,
);

/// Tracks a download independently of the visible side.
final exportProvider = NotifierProvider<ExportController, AsyncValue<void>>(ExportController.new);

/// Exports a snapshot of the current settings.
class ExportController extends Notifier<AsyncValue<void>> {
  @override
  AsyncValue<void> build() {
    ref.watch(sourceProvider);
    return const AsyncData(null);
  }

  /// Avoids duplicate clicks and names manual passes in printing order.
  Future<void> download(Output output) async {
    final Plan? plan = ref.read(planProvider);
    if (state.isLoading || plan == null || !plan.valid) return;
    final String base = plan.settings.proof
        ? 'Focale-test'
        : '${plan.source.name.replaceFirst(RegExp(r'\.pdf$', caseSensitive: false), '')}-booklet';
    final String suffix = switch (output) {
      .duplex => '',
      .fronts => '-1-fronts',
      .backs => '-2-backs',
    };
    final String name = plan.zip ? '$base.zip' : '$base$suffix.pdf';
    state = const AsyncLoading();
    final AsyncValue<void> result = await AsyncValue.guard(() => ref.read(hostProvider).save(name, plan.job, output));
    if (ref.mounted && identical(plan.source, ref.read(sourceProvider))) state = result;
  }
}
