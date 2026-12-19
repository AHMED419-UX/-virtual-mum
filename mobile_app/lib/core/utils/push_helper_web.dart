import 'dart:convert';
import 'dart:js_interop';

@JS('vmSubscribeWebPush')
external JSPromise<JSString>? _vmSubscribeWebPush(JSString vapidPublicKey);

@JS('vmGetPushStatus')
external JSPromise<JSString>? _vmGetPushStatus();

@JS('vmRequestNotificationPermission')
external JSPromise<JSString>? _vmRequestNotificationPermission();

@JS('vmShowLocalNotification')
external JSPromise<JSBoolean>? _vmShowLocalNotification(
  JSString title,
  JSString body,
  JSString tag,
);

Future<String> requestBrowserNotificationPermissionPlatform() async {
  try {
    final promise = _vmRequestNotificationPermission();
    if (promise == null) return 'unsupported';
    return (await promise.toDart).toDart;
  } catch (_) {
    return 'error';
  }
}

Future<Map<String, dynamic>> getBrowserPushStatusPlatform() async {
  try {
    final promise = _vmGetPushStatus();
    if (promise == null) return {'supported': false, 'subscribed': false};
    final raw = (await promise.toDart).toDart;
    return Map<String, dynamic>.from(jsonDecode(raw) as Map);
  } catch (_) {
    return {'supported': false, 'subscribed': false, 'reason': 'unavailable'};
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
  } catch (_) {
    return {'ok': false, 'reason': 'subscription_failed'};
  }
}

Future<bool> showBrowserLocalNotificationPlatform(
  String title,
  String body,
  String tag,
) async {
  try {
    final promise = _vmShowLocalNotification(title.toJS, body.toJS, tag.toJS);
    if (promise == null) return false;
    return (await promise.toDart).toDart;
  } catch (_) {
    return false;
  }
}
