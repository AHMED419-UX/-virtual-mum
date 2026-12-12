import 'push_helper_stub.dart'
    if (dart.library.js_interop) 'push_helper_web.dart' as platform;

Future<Map<String, dynamic>> subscribeBrowserWebPush(String vapidPublicKey) =>
    platform.subscribeBrowserWebPushPlatform(vapidPublicKey);

Future<Map<String, dynamic>> getBrowserPushStatus() =>
    platform.getBrowserPushStatusPlatform();

Future<String> requestBrowserNotificationPermission() =>
    platform.requestBrowserNotificationPermissionPlatform();
