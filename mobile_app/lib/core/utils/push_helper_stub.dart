Future<Map<String, dynamic>> getBrowserPushStatusPlatform() async {
  return {'supported': false, 'subscribed': false, 'permission': 'unsupported'};
}

Future<String> requestBrowserNotificationPermissionPlatform() async {
  return 'unsupported';
}

Future<Map<String, dynamic>> subscribeBrowserWebPushPlatform(
  String vapidPublicKey,
) async {
  return {'ok': false, 'reason': 'unsupported'};
}
