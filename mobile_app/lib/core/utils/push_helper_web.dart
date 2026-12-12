import 'dart:convert';
import 'dart:js_interop';

@JS('vmSubscribeWebPush')
external JSPromise<JSString>? _vmSubscribeWebPush(JSString vapidPublicKey);

@JS('vmGetPushStatus')
external JSPromise<JSString>? _vmGetPushStatus();

@JS('vmRequestNotificationPermission')
external JSPromise<JSString>? _vmRequestNotificationPermission();

Future<String> requestBrowserNotificationPermissionPlatform() async {
  try {
    final promise = _vmRequestNotificationPermission();
    if (promise == null) return 'unsupported';
    return (await promise.toDart).toDart;
  } catch (e) {
    return 'error:$e';
  }
}

Future<Map<String, dynamic>> getBrowserPushStatusPlatform() async {
  try {
    final promise = _vmGetPushStatus();
    if (promise == null) return {'supported': false, 'subscribed': false};
    final raw = (await promise.toDart).toDart;
    return Map<String, dynamic>.from(jsonDecode(raw) as Map);
  } catch (e) {
    return {'supported': false, 'subscribed': false, 'reason': '$e'};
  }
}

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
