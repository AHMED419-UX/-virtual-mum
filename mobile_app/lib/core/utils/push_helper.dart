import 'push_helper_stub.dart'
    if (dart.library.js_interop) 'push_helper_web.dart' as platform;

Future<Map<String, dynamic>> subscribeBrowserWebPush(String vapidPublicKey) =>
    platform.subscribeBrowserWebPushPlatform(vapidPublicKey);

Future<Map<String, dynamic>> getBrowserPushStatus() =>
    platform.getBrowserPushStatusPlatform();

Future<String> requestBrowserNotificationPermission() =>
    platform.requestBrowserNotificationPermissionPlatform();

Future<bool> showBrowserLocalNotification({
  required String title,
  required String body,
  String tag = 'virtual-mum-local',
}) =>
    platform.showBrowserLocalNotificationPlatform(title, body, tag);

/// Shared user-friendly Arabic feedback for Web Push outcomes (never leaks raw JS exceptions).
String pushErrorFeedback(String reason, {bool localReady = false}) {
  final clean = reason.trim();
  final lower = clean.toLowerCase();
  if (clean == 'push_service_blocked' ||
      lower.contains('push service error') ||
      lower.contains('aborterror')) {
    return localReady
        ? 'تم تفعيل تنبيهات المتصفح أثناء فتح التطبيق ✅ لكن المتصفح يحجب إشعارات الخلفية حاليًا (في Brave فعّل "Use Google services for push messaging" من الإعدادات، أو استخدم Chrome/Gmail).'
        : 'المتصفح يحجب خدمة إشعارات الخلفية حاليًا (في Brave فعّل "Use Google services for push messaging" من الإعدادات، أو استخدم Chrome/تنبيهات البريد).';
  }
  switch (clean) {
    case 'denied':
      return 'إذن الإشعارات مرفوض في المتصفح (أو التصفح الخفي) — افتح إعدادات الموقع بجانب الرابط واجعله "سماح".';
    case 'default':
      return 'لم يتم قبول إذن الإشعارات بعد — اضغط "سماح / Allow" عند ظهور نافذة المتصفح.';
    case 'ios_homescreen':
      return 'على iPhone/iPad: اضغط مشاركة ثم "إضافة للشاشة الرئيسية" وافتح التطبيق لتفعيل الإشعارات.';
    case 'unsupported':
      return 'إشعارات الويب غير مدعومة في هذا المتصفح — يمكنك تفعيل تنبيهات البريد أو تطبيق Android.';
    default:
      return localReady
          ? 'تم السماح بالتنبيهات أثناء فتح التطبيق ✅ وتعذر ربط إشعارات الخلفية حاليًا — يمكنك استخدام تنبيهات البريد كبديل.'
          : 'تعذر إكمال اشتراك الإشعارات حاليًا — تأكد من إعدادات المتصفح أو فعّل تنبيهات البريد.';
  }
}
