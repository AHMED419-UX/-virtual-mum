import 'dart:convert';
import 'dart:js_interop';

@JS('vmSubscribeWebPush')
external JSPromise<JSString>? _vmSubscribeWebPush(JSString vapidPublicKey);

Future<Map<String, dynamic>> subscribeBrowserWebPushPlatform(
  String vapidPublicKey,
) async {
  try {
    final promise = _vmSubscribeWebPush(vapidPublicKey.toJS);
    if (promise == null) return {'ok': false, 'reason': 'unsupported'};
    final raw = (await promise.toDart).toDart;
    return Map<String, dynamic>.from(jsonDecode(raw) as Map);
  } catch (e) {
    return {'ok': false, 'reason': '$e'};
  }
}
