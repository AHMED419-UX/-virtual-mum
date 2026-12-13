import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

typedef NotificationActionHandler = Future<void> Function(
  String reminderId,
  String action,
);

class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;
  bool _tzInitialized = false;
  NotificationActionHandler? _onAction;

  void _ensureTimeZonesInitialized() {
    if (_tzInitialized) return;
    tz_data.initializeTimeZones();
    _tzInitialized = true;
  }

  Future<void> init({NotificationActionHandler? onAction}) async {
    _onAction = onAction;
    if (_initialized || kIsWeb) {
      return;
    }

    const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
    const darwinSettings = DarwinInitializationSettings();
    const windowsSettings = WindowsInitializationSettings(
      appName: 'Virtual Mum',
      appUserModelId: 'com.virtualmum.app',
      guid: '8d9c8e33-4a91-4f42-b78c-1f2c9a6e1101',
    );

    const initSettings = InitializationSettings(
      android: androidSettings,
      iOS: darwinSettings,
      macOS: darwinSettings,
      windows: windowsSettings,
    );

    try {
      await _plugin.initialize(
        settings: initSettings,
        onDidReceiveNotificationResponse: _handleResponse,
      );
      if (defaultTargetPlatform == TargetPlatform.android) {
        final androidImpl = _plugin
            .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin>();
        await androidImpl?.requestNotificationsPermission();
      }
      _initialized = true;
    } catch (_) {
      // Safe fallback in headless/test environments
    }
  }

  void _handleResponse(NotificationResponse response) {
    final payload = response.payload;
    final actionId = response.actionId;
    if (payload == null || actionId == null || _onAction == null) return;
    try {
      final decoded = jsonDecode(payload) as Map<String, dynamic>;
      final reminderId = decoded['reminder_id'] as String?;
      if (reminderId != null &&
          (actionId == 'done' || actionId == 'pass' || actionId == 'snooze')) {
        _onAction!(reminderId, actionId);
      }
    } catch (_) {}
  }

  Future<void> scheduleReminder({
    required String reminderId,
    required String title,
    required DateTime dueAt,
    String? notes,
  }) async {
    if (!_initialized || kIsWeb) return;
    _ensureTimeZonesInitialized();
    final targetTime = dueAt.isAfter(DateTime.now())
        ? dueAt
        : DateTime.now().add(const Duration(seconds: 10));

    final androidDetails = AndroidNotificationDetails(
      'virtual_mum_reminders',
      'التذكيرات الذكية',
      channelDescription: 'تنبيهات ومتابعة تذكيرات Virtual Mum الودية',
      importance: Importance.high,
      priority: Priority.high,
      actions: const [
        AndroidNotificationAction('done', 'تمت'),
        AndroidNotificationAction('pass', 'تخطي'),
        AndroidNotificationAction('snooze', 'تأجيل 15 دقيقة'),
      ],
    );

    final details = NotificationDetails(
      android: androidDetails,
      iOS: const DarwinNotificationDetails(),
    );

    try {
      await _plugin.zonedSchedule(
        id: reminderId.hashCode & 0x7fffffff,
        title: 'Virtual Mum Reminder',
        body: notes != null && notes.isNotEmpty ? '$title — $notes' : title,
        scheduledDate: tz.TZDateTime.from(targetTime.toUtc(), tz.UTC),
        notificationDetails: details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: jsonEncode({'reminder_id': reminderId}),
      );
    } catch (_) {}
  }

  Future<void> cancelReminder(String reminderId) async {
    if (!_initialized || kIsWeb) return;
    try {
      await _plugin.cancel(id: reminderId.hashCode & 0x7fffffff);
    } catch (_) {}
  }

  Future<void> showFriendlyFollowup(String title, String body) async {
    if (!_initialized || kIsWeb) return;
    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        'virtual_mum_wellbeing',
        'الاطمئنان اليومي',
        importance: Importance.defaultImportance,
      ),
      iOS: DarwinNotificationDetails(),
    );
    try {
      await _plugin.show(
        id: DateTime.now().millisecondsSinceEpoch & 0x7fffffff,
        title: title,
        body: body,
        notificationDetails: details,
      );
    } catch (_) {}
  }
}
