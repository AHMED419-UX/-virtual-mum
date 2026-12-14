import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'image_helper.dart';

@JS('vmCompressImageBase64')
external JSPromise<JSString?>? _vmCompressImageBase64(
  JSString base64Input,
  JSString mimeType,
  JSNumber maxDim,
  JSNumber quality,
);

Future<PreparedImage> prepareImageForUploadPlatform(
  Uint8List rawBytes,
  String mimeType,
) async {
  final rawB64 = base64Encode(rawBytes);
  try {
    final promise = _vmCompressImageBase64(
      rawB64.toJS,
      mimeType.toJS,
      1280.toJS,
      0.82.toJS,
    );
    if (promise != null) {
      final result = await promise.toDart.timeout(const Duration(seconds: 6));
      final compressedB64 = result?.toDart;
      if (compressedB64 != null && compressedB64.isNotEmpty) {
        final compressedBytes = base64Decode(compressedB64);
        if (compressedBytes.isNotEmpty &&
            (compressedBytes.lengthInBytes < rawBytes.lengthInBytes ||
                rawBytes.lengthInBytes > 1200000)) {
          return PreparedImage(
            bytes: compressedBytes,
            base64Data: compressedB64,
            mimeType: 'image/jpeg',
          );
        }
      }
    }
  } catch (_) {
    // Fall back to original image bytes if browser canvas compression fails.
  }
  return PreparedImage(
    bytes: rawBytes,
    base64Data: rawB64,
    mimeType: mimeType,
  );
}
