import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:focale_tools/files.dart';
import 'package:focale_tools/workspace.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp, GlobalMaterialLocalizations;
import 'package:web/web.dart' as web;

/// Connects the picker, paste and drop targets after Flutter starts.
@JS('focaleHost.attach')
external void _attach(JSFunction callback);

/// Returns to the landing page when the last file is removed.
@JS('focaleHost.display')
external void displayTool(bool active);

/// Requests a picker in the current browser gesture.
@JS('focaleHost.choose')
external void chooseFiles();

/// Presents a fresh reader for every file. Overlapping reads share a buffer.
void listenForFiles(void Function(List<SourceFile>) receive, {Future<bool> Function(web.File)? edit}) {
  SourceFile source(web.File file) {
    Future<Uint8List>? pending;
    return SourceFile(
      name: file.name,
      size: file.size,
      edit: edit == null ? null : () => edit(file),
      read: () => pending ??= file
          .arrayBuffer()
          .toDart
          .then((buffer) => buffer.toDart.asUint8List())
          .whenComplete(() => pending = null),
    );
  }

  _attach(((JSArray<web.File> selection) => receive(selection.toDart.map(source).toList())).toJS);
}

/// Keeps the blob alive while the browser starts saving it.
void downloadFile(String name, Uint8List bytes, {String type = 'application/octet-stream'}) {
  final String url = web.URL.createObjectURL(web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: type)));
  final web.HTMLAnchorElement anchor = web.HTMLAnchorElement()
    ..href = url
    ..download = name;
  anchor.click();
  Timer(const Duration(seconds: 30), () => web.URL.revokeObjectURL(url));
}

/// Runs one job in a dedicated worker and releases its memory afterwards.
///
/// Returns null if the worker rejects the job. A crash, a delay of more than
/// one minute or [cancellation] stops the worker and throws an error.
Future<JSAny?> runWorker(String script, List<Object> request, {Future<Never>? cancellation}) async {
  final web.Worker worker = web.Worker(script.toJS);
  final Completer<JSAny?> reply = Completer();
  try {
    worker.onmessage = ((web.MessageEvent event) {
      if (!reply.isCompleted) reply.complete(event.data);
    }).toJS;
    worker.onerror = ((web.Event event) {
      if (!reply.isCompleted) reply.completeError(StateError('Worker stopped.'));
    }).toJS;
    worker.postMessage(request.jsify());
    return await Future.any([reply.future, ?cancellation]).timeout(const Duration(minutes: 1));
  } finally {
    worker.terminate();
  }
}

/// Reads a setting from the localized page, or null if it is absent or empty.
String? pageAttribute(String name) => switch (web.document.documentElement!.getAttribute(name)) {
  null || '' => null,
  final String value => value,
};

/// Starts the Flutter part of a tool with the providers prepared by its entry point.
void runTool({
  required ProviderContainer container,
  required Locale locale,
  required Iterable<Locale> supportedLocales,
  required Widget home,
}) => runApp(
  UncontrolledProviderScope(
    container: container,
    child: _toolApp(locale: locale, supportedLocales: supportedLocales, home: home),
  ),
);

/// Uses the localized page title and its CSS palette throughout Flutter startup.
Widget _toolApp({required Locale locale, required Iterable<Locale> supportedLocales, required Widget home}) {
  final web.CSSStyleDeclaration style = web.window.getComputedStyle(web.document.documentElement!);
  final FThemeData theme = appTheme(
    language: locale.toLanguageTag(),
    color: (name) {
      final String hex = style.getPropertyValue('--color-$name').trim().substring(1);
      return Color(int.parse('ff$hex', radix: 16));
    },
  );
  return MaterialApp(
    title: web.document.title,
    debugShowCheckedModeBanner: false,
    locale: locale,
    supportedLocales: supportedLocales,
    localizationsDelegates: const [FLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
    builder: (context, child) => FTheme(data: theme, child: child!),
    home: home,
  );
}
