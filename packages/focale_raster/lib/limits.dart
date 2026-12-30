import 'dart:typed_data';

/// Upper bound for an individual file before reading its bytes.
const int maxInputBytes = 64 * 1024 * 1024;

/// Maximum number of RGBA pixels in a decoded canvas.
const int maxPixels = 24000000;

/// Upper bound for encoded images held in memory.
const int maxOutputBytes = 96 * 1024 * 1024;

/// Rejects empty or oversized input before the codecs allocate memory.
void checkBytes(Uint8List bytes) {
  if (bytes.isEmpty || bytes.length > maxInputBytes) throw const FormatException('Invalid input size');
}
