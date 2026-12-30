import 'package:focale_raster/limits.dart';

export 'package:focale_raster/limits.dart';

/// Decoded layer budget, equivalent to four full RGBA8 canvases.
const int maxLayerBytes = maxPixels * 4 * 4;

/// Work estimate allowed for a composition, including groups and effect margins.
const double maxLayerWork = 8e9;

/// Maximum number of layer records in a layered document.
const int maxLayers = 4096;

/// Maximum nesting depth of a layer tree.
const int maxLayerDepth = 32;
