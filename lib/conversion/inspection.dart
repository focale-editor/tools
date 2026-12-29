import 'dart:typed_data';

import 'package:animcodec/animcodec.dart' as animation;
import 'package:focale_convert/conversion/limits.dart';
import 'package:focale_convert/conversion/photoshop.dart';
import 'package:focale_convert/conversion/portable.dart';
import 'package:imcodec/imcodec.dart' as img;
import 'package:psdkit/psdkit.dart' show PsdDocument;

/// Facts about an original that can affect the conversion settings.
enum SourceFeature {
  /// SVG markup can be kept when changing its compression.
  vector,

  /// An editable Focale vector scene can be exported directly to SVG.
  artwork,

  /// PDF or Illustrator artwork is rendered one page at a time.
  page,

  /// Visible document layers will be composited.
  layers,

  /// Photoshop stores a composite separately from its layers.
  photoshop,

  /// Compose can render the available Photoshop layers directly.
  photoshopLayers,

  /// Neither a merged image nor a supported layer stack is available.
  missingComposite,

  /// The original contains more than one animation frame.
  animated,

  /// At least one colour channel exceeds eight bits.
  highDepth,

  /// The source has embedded descriptive data or a colour profile.
  metadata,

  /// A decoded pixel is not fully opaque.
  transparency,
}

/// Identifies losses without retaining any personal data from the image.
Set<SourceFeature> metadataFeatures(img.DecodedImageMetadata? info) => {
  if (info != null && info.bitsPerChannel > 8) SourceFeature.highDepth,
  if (info != null &&
      (info.exifMetadata != null ||
          info.iptcMetadata != null ||
          info.xmpMetadata != null ||
          info.extendedXmpMetadata != null ||
          info.iccProfile != null))
    SourceFeature.metadata,
};

/// Inspects the original in the portable worker without decoding its pixels.
///
/// A codec may accept a file even if an optional metadata packet or an
/// animation beyond its first frame cannot be read. Keep independent findings.
Set<SourceFeature> inspectSource(Uint8List bytes) {
  checkBytes(bytes);
  if (isPhotoshop(bytes)) {
    final PsdDocument document = readPhotoshop(bytes);
    return {
      if (!missingComposite(document))
        SourceFeature.photoshop
      else if (photoshopLayers(document) != null)
        SourceFeature.photoshopLayers
      else ...{
        SourceFeature.photoshop,
        SourceFeature.missingComposite,
      },
      if (document.depth > 8) SourceFeature.highDepth,
    };
  }
  final img.ImageFormat? format = img.ImageFormat.sniff(bytes);
  if (format == null) return {};
  final Set<SourceFeature> features = {};
  if (animation.animationFormat(bytes) != null) {
    try {
      final animation.AnimationInfo? info = animation.inspectAnimation(
        bytes,
        options: const animation.AnimationDecodeOptions(maxCanvasPixels: maxPixels, maxEncodedBytes: maxInputBytes),
      );
      if (info != null && info.isAnimated) features.add(SourceFeature.animated);
    } on animation.AnimationCodecException {
      // The still decoder remains usable for incomplete animation data.
    }
  }
  try {
    features.addAll(metadataFeatures(img.inspectImage(bytes)));
  } on img.ImageCodecException {
    // Metadata inspection is optional for conversion.
  }
  return features;
}

/// Checks actual samples instead of assuming that an alpha channel is used.
bool hasTransparency(img.Image image) {
  final Uint8List pixels = image.bytes;
  for (int i = 3; i < pixels.length; i += 4) {
    if (pixels[i] < 255) return true;
  }
  return false;
}
