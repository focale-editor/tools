import 'dart:typed_data';

import 'package:focale_convert/conversion/formats.dart';
import 'package:focale_raster/codec.dart';
import 'package:imcodec_native/imcodec_native.dart' as img;

export 'package:focale_raster/codec.dart' show decodeRaster, initializeCodecs, rasterFormat;

/// Rejects document and portable outputs before calling the shared still encoder.
Future<Uint8List> encodeRaster(img.Image image, {required OutputFormat format, int quality = 85}) =>
    encodeStill(image, format: StillFormat.values.byName(format.name), quality: quality);
