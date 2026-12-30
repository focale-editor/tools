import 'dart:typed_data';

import 'package:archive/archive.dart';

/// A browser file whose bytes are loaded on demand and released after use.
final class SourceFile {
  /// Display name supplied by the operating system.
  final String name;

  /// Encoded input length in bytes.
  final int size;

  /// Loads a fresh buffer without retaining it in the document list.
  final Future<Uint8List> Function() read;

  /// Requests an explicit handoff of the original file to the editor.
  final Future<bool> Function()? edit;

  /// Creates a lazy source, including for clipboard images.
  const SourceFile({required this.name, required this.size, required this.read, this.edit});
}

/// Maximum number of files admitted by the browser tools.
const int maxFiles = 20;

/// Produces safe, case-insensitively unique names even for mixed input types.
String outputName(String sourceName, String extension, Set<String> used) {
  final String stem = sourceName
      .split(RegExp(r'[/\\]'))
      .last
      .replaceFirst(RegExp(r'\.[^.]*$'), '')
      .replaceAll(RegExp(r'[\x00-\x1f<>:"|?*]'), '_')
      .trim();
  final String base = stem.replaceFirst(RegExp(r'^\.+'), '').trim();
  final String root = base.isEmpty ? 'image' : base;
  String name = '$root.$extension';
  int index = 2;
  while (!used.add(name.toLowerCase())) {
    name = '$root (${index++}).$extension';
  }
  return name;
}

/// Stores already-compressed files without wasting time recompressing them.
Uint8List packFiles(Iterable<(String, Uint8List)> files) {
  final Archive archive = Archive();
  for (final (String name, Uint8List bytes) in files) {
    archive.addFile(ArchiveFile.bytes(name, bytes)..compression = CompressionType.none);
  }
  return ZipEncoder().encodeBytes(archive);
}
