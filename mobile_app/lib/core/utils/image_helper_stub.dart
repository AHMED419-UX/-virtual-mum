import 'dart:convert';
import 'dart:typed_data';

import 'image_helper.dart';

Future<PreparedImage> prepareImageForUploadPlatform(
  Uint8List rawBytes,
  String mimeType,
) async {
  return PreparedImage(
    bytes: rawBytes,
    base64Data: base64Encode(rawBytes),
    mimeType: mimeType,
  );
}
