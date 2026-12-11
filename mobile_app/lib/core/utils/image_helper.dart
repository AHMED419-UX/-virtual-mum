import 'dart:typed_data';

import 'image_helper_stub.dart'
    if (dart.library.js_interop) 'image_helper_web.dart' as platform;

class PreparedImage {
  final Uint8List bytes;
  final String base64Data;
  final String mimeType;

  const PreparedImage({
    required this.bytes,
    required this.base64Data,
    required this.mimeType,
  });
}

String detectImageMimeType(Uint8List bytes, [String? filename]) {
  if (bytes.length >= 4 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47) {
    return 'image/png';
  }
  if (bytes.length >= 3 &&
      bytes[0] == 0xFF &&
      bytes[1] == 0xD8 &&
      bytes[2] == 0xFF) {
    return 'image/jpeg';
  }
  if (bytes.length >= 12 &&
      bytes[0] == 0x52 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[3] == 0x46 &&
      bytes[8] == 0x57 &&
      bytes[9] == 0x45 &&
      bytes[10] == 0x42 &&
      bytes[11] == 0x50) {
    return 'image/webp';
  }
  if (bytes.length >= 4 &&
      bytes[0] == 0x47 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[3] == 0x38) {
    return 'image/gif';
  }
  final lower = (filename ?? '').toLowerCase();
  if (lower.endsWith('.png')) return 'image/png';
  if (lower.endsWith('.webp')) return 'image/webp';
  return 'image/jpeg';
}

Future<PreparedImage> prepareImageForUpload(
  Uint8List rawBytes, {
  String? filename,
}) {
  final mime = detectImageMimeType(rawBytes, filename);
  return platform.prepareImageForUploadPlatform(rawBytes, mime);
}
