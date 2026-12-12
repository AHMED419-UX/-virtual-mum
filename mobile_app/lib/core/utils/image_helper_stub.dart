import 'dart:convert';
import 'package:flutter/foundation.dart';

import 'image_helper.dart';

Future<PreparedImage> prepareImageForUploadPlatform(
  Uint8List rawBytes,
  String mimeType,
) async {
  final base64Data = await compute(base64Encode, rawBytes);
  return PreparedImage(
    bytes: rawBytes,
    base64Data: base64Data,
    mimeType: mimeType,
  );
}
