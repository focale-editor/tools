import 'dart:typed_data';

/// Upper bound for an individual file before reading its bytes.
const int maxInputBytes = 64 * 1024 * 1024;

/// Maximum number of RGBA pixels in a decoded canvas.
const int maxPixels = 24000000;

/// Upper bound for encoded images held in memory.
const int maxOutputBytes = 96 * 1024 * 1024;

/// Decoded layer budget, equivalent to four full RGBA8 canvases.
const int maxLayerBytes = maxPixels * 4 * 4;

/// Work estimate allowed for a composition, including groups and effect margins.
const double maxLayerWork = 8e9;

/// Maximum number of layer records in a layered document.
const int maxLayers = 4096;

/// Maximum nesting depth of a layer tree.
const int maxLayerDepth = 32;

/// Rejects empty or oversized input before the codecs allocate memory.
void checkBytes(Uint8List bytes) {
  if (bytes.isEmpty || bytes.length > maxInputBytes) throw const FormatException('Invalid input size');
}
