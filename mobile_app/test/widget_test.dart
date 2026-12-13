import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:virtual_mum_app/core/api/api_client.dart';
import 'package:virtual_mum_app/core/models/models.dart';
import 'package:virtual_mum_app/core/utils/arabic_date.dart';
import 'package:virtual_mum_app/core/widgets/cosmic_backdrop.dart';
import 'package:virtual_mum_app/features/chat/chat_screen.dart';
import 'package:virtual_mum_app/features/daily/daily_hub_screen.dart';
import 'package:virtual_mum_app/features/memory_vault/memory_vault_screen.dart';
import 'package:virtual_mum_app/features/reminders/reminders_screen.dart';
import 'package:virtual_mum_app/features/safety_social/safety_social_screen.dart';
import 'package:virtual_mum_app/main.dart';

void main() {
  testWidgets(
    'Virtual Mum simplified onboarding, readable chat, interactive reminder card, separated tabs, and desktop layout test',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final chatCompleter = Completer<http.Response>();
      final capturedChatBodies = <Map<String, dynamic>>[];
      var patchReminderCalls = 0;
      var deleteReminderCalls = 0;
      var saveDailyPlanCalls = 0;
      var tapAzkarCalls = 0;
      var savePrayerSettingsCalls = 0;

      final now = DateTime.now();
      final todayDueIso =
          DateTime(now.year, now.month, now.day, 23, 30).toIso8601String();
      final upcomingDueIso = now.add(const Duration(days: 2)).toIso8601String();

      final mockHttp = MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/chat/stream')) {
          return http.Response('{"detail": "use /chat fallback in test"}', 501);
        }
        if (path.endsWith('/chat')) {
          capturedChatBodies.add(
            jsonDecode(request.body) as Map<String, dynamic>,
          );
          return chatCompleter.future;
        }
        if (path.endsWith('/persona/baseline')) {
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'user': {
                  'id': 'u1',
                  'display_name': 'أحمد',
                  'locale': 'ar_eg',
                  'baseline_role': 'roasting_mum',
                  'radar_opt_in': true,
                  'incognito_default': false,
                  'location_consent': true,
                },
                'persona': {
                  'user_id': 'u1',
                  'baseline_role': 'roasting_mum',
                  'traits': {'encouragement_style': 'tough_love_roast'},
                  'interaction_count': 1,
                  'updated_at': '2026-12-10T12:00:00Z',
                },
              }),
            ),
            200,
          );
        }
        if (path.endsWith('/messages')) {
          return http.Response(jsonEncode({'messages': []}), 200);
        }
        if (path.endsWith('/auth/config')) {
          return http.Response(
            jsonEncode({
              'google_oauth_configured': true,
              'gmail_smtp_configured': true,
            }),
            200,
          );
        }
        if (path.endsWith('/reminders') && request.method == 'GET') {
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'reminders': [
                  {
                    'id': 'r1',
                    'title': 'مراجعة المشروع اليوم',
                    'due_at': todayDueIso,
                    'status': 'pending',
                    'snooze_count': 0,
                    'pass_count': 0,
                    'email_sent_at': null,
                  },
                  {
                    'id': 'r2',
                    'title': 'تحضير العرض القادم',
                    'due_at': upcomingDueIso,
                    'status': 'pending',
                    'snooze_count': 0,
                    'pass_count': 0,
                    'email_sent_at': null,
                  },
                  {
                    'id': 'r3',
                    'title': 'ترتيب المكتب',
                    'due_at': todayDueIso,
                    'status': 'done',
                    'snooze_count': 0,
                    'pass_count': 0,
                    'email_sent_at': null,
                  },
                ],
              }),
            ),
            200,
          );
        }
        if (path.contains('/reminders/') && request.method == 'PATCH') {
          patchReminderCalls++;
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'reminder': {
                  'id': 'r99',
                  'title': body['title'] ?? 'مذاكرة الفيزياء (معدل)',
                  'due_at': body['due_at'] ?? todayDueIso,
                  'status': 'pending',
                  'snooze_count': 0,
                  'pass_count': 0,
                },
              }),
            ),
            200,
          );
        }
        if (path.contains('/reminders/') && request.method == 'DELETE') {
          deleteReminderCalls++;
          return http.Response(jsonEncode({'deleted': true}), 200);
        }
        if (path.endsWith('/persona')) {
          return http.Response(
            jsonEncode({
              'user_id': 'u1',
              'baseline_role': 'warm_companion',
              'traits': {
                'humor_level': 2,
                'formality_level': 2,
                'response_length': 'balanced',
                'encouragement_style': 'gentle_practical',
                'preferred_language': 'ar_eg',
              },
              'interaction_count': 1,
              'updated_at': '2026-12-10T12:00:00Z',
            }),
            200,
          );
        }
        if (path.endsWith('/memories')) {
          return http.Response(jsonEncode({'memories': []}), 200);
        }
        if (path.endsWith('/emergency-contacts')) {
          return http.Response(jsonEncode({'contacts': []}), 200);
        }
        if (path.endsWith('/friends')) {
          return http.Response(jsonEncode({'friendships': []}), 200);
        }
        if (path.endsWith('/goals')) {
          return http.Response(jsonEncode({'goals': []}), 200);
        }
        if (path.endsWith('/blocks')) {
          return http.Response(jsonEncode({'blocks': []}), 200);
        }
        if (path.endsWith('/daily-plan') && request.method == 'GET') {
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'plan_date': todayDueIso.substring(0, 10),
                'items': [],
                'azkar': [
                  {
                    'key': 'subhanallah_wabihamdihi',
                    'title': 'سبحان الله وبحمده',
                    'subtitle': '«مَن قال سبحان الله وبحمده في يوم مائة مرة...»',
                    'count': 0,
                    'target': 100,
                    'is_completed': false,
                  },
                ],
              }),
            ),
            200,
          );
        }
        if (path.endsWith('/daily-plan') && request.method == 'PUT') {
          saveDailyPlanCalls++;
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final rawItems = (body['items'] as List<dynamic>?) ?? const [];
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'plan_date': body['plan_date'],
                'items': [
                  for (int i = 0; i < rawItems.length; i++)
                    {
                      'id': 'dp-$i',
                      'plan_date': body['plan_date'],
                      'category': (rawItems[i] as Map)['category'],
                      'details': (rawItems[i] as Map)['details'],
                      'remind_at_time': (rawItems[i] as Map)['remind_at_time'],
                      'remind_enabled': true,
                      'reminder_id': 'rem-dp-$i',
                      'is_done': false,
                      'position': i,
                    },
                ],
                'synced_reminders': [
                  if (rawItems.isNotEmpty)
                    {
                      'id': 'rem-dp-0',
                      'title':
                          '${(rawItems[0] as Map)['category']}: ${(rawItems[0] as Map)['details']}',
                      'due_at': upcomingDueIso,
                      'status': 'pending',
                      'snooze_count': 0,
                      'pass_count': 0,
                    },
                ],
                'azkar': [],
              }),
            ),
            200,
          );
        }
        if (path.endsWith('/daily-plan/azkar/tap') && request.method == 'POST') {
          tapAzkarCalls++;
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'plan_date': todayDueIso.substring(0, 10),
                'azkar': [
                  {
                    'key': 'subhanallah_wabihamdihi',
                    'title': 'سبحان الله وبحمده',
                    'subtitle': '«مَن قال سبحان الله وبحمده في يوم مائة مرة...»',
                    'count': 1,
                    'target': 100,
                    'is_completed': false,
                  },
                ],
              }),
            ),
            200,
          );
        }
        if (path.endsWith('/prayer-times') && request.method == 'GET') {
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'local_date': todayDueIso.substring(0, 10),
                'next_prayer': {
                  'key': 'asr',
                  'name_ar': 'العصر',
                  'notifiable': true,
                  'time_24': '14:38',
                  'time_12': '2:38 م',
                  'iso': upcomingDueIso,
                  'remaining_label': 'بعد ساعة و12 دقيقة',
                },
                'prayers': [
                  {'key': 'fajr', 'name_ar': 'الفجر', 'notifiable': true, 'time_24': '05:09', 'time_12': '5:09 ص', 'iso': todayDueIso},
                  {'key': 'sunrise', 'name_ar': 'الشروق', 'notifiable': false, 'time_24': '06:41', 'time_12': '6:41 ص', 'iso': todayDueIso},
                  {'key': 'dhuhr', 'name_ar': 'الظهر', 'notifiable': true, 'time_24': '11:49', 'time_12': '11:49 ص', 'iso': todayDueIso},
                  {'key': 'asr', 'name_ar': 'العصر', 'notifiable': true, 'time_24': '14:38', 'time_12': '2:38 م', 'iso': upcomingDueIso},
                  {'key': 'maghrib', 'name_ar': 'المغرب', 'notifiable': true, 'time_24': '16:57', 'time_12': '4:57 م', 'iso': upcomingDueIso},
                  {'key': 'isha', 'name_ar': 'العشاء', 'notifiable': true, 'time_24': '18:20', 'time_12': '6:20 م', 'iso': upcomingDueIso},
                ],
                'settings': {
                  'city_name': 'القاهرة',
                  'latitude': 30.0444,
                  'longitude': 31.2357,
                  'method': 'egypt',
                  'notify_enabled': false,
                  'lead_minutes': 0,
                  'enabled_prayers': ['fajr', 'dhuhr', 'asr', 'maghrib', 'isha'],
                },
                'cities': [
                  {'name': 'القاهرة', 'lat': 30.0444, 'lon': 31.2357, 'tz': 120, 'method': 'egypt'},
                  {'name': 'الإسكندرية', 'lat': 31.2001, 'lon': 29.9187, 'tz': 120, 'method': 'egypt'},
                ],
                'synced_reminders': [],
              }),
            ),
            200,
          );
        }
        if (path.endsWith('/prayer-settings') && request.method == 'PUT') {
          savePrayerSettingsCalls++;
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'local_date': todayDueIso.substring(0, 10),
                'next_prayer': {
                  'key': 'asr',
                  'name_ar': 'العصر',
                  'notifiable': true,
                  'time_24': '14:38',
                  'time_12': '2:38 م',
                  'iso': upcomingDueIso,
                  'remaining_label': 'بعد ساعة و12 دقيقة',
                },
                'prayers': [
                  {'key': 'fajr', 'name_ar': 'الفجر', 'notifiable': true, 'time_24': '05:09', 'time_12': '5:09 ص', 'iso': todayDueIso},
                  {'key': 'sunrise', 'name_ar': 'الشروق', 'notifiable': false, 'time_24': '06:41', 'time_12': '6:41 ص', 'iso': todayDueIso},
                  {'key': 'dhuhr', 'name_ar': 'الظهر', 'notifiable': true, 'time_24': '11:49', 'time_12': '11:49 ص', 'iso': todayDueIso},
                  {'key': 'asr', 'name_ar': 'العصر', 'notifiable': true, 'time_24': '14:38', 'time_12': '2:38 م', 'iso': upcomingDueIso},
                  {'key': 'maghrib', 'name_ar': 'المغرب', 'notifiable': true, 'time_24': '16:57', 'time_12': '4:57 م', 'iso': upcomingDueIso},
                  {'key': 'isha', 'name_ar': 'العشاء', 'notifiable': true, 'time_24': '18:20', 'time_12': '6:20 م', 'iso': upcomingDueIso},
                ],
                'settings': {
                  'city_name': body['city_name'] ?? 'القاهرة',
                  'latitude': body['latitude'] ?? 30.0444,
                  'longitude': body['longitude'] ?? 31.2357,
                  'method': body['method'] ?? 'egypt',
                  'notify_enabled': body['notify_enabled'] ?? true,
                  'lead_minutes': body['lead_minutes'] ?? 0,
                  'enabled_prayers': body['enabled_prayers'] ?? ['fajr', 'dhuhr', 'asr', 'maghrib', 'isha'],
                },
                'cities': [
                  {'name': 'القاهرة', 'lat': 30.0444, 'lon': 31.2357, 'tz': 120, 'method': 'egypt'},
                ],
                'synced_reminders': [
                  {
                    'id': 'rem-prayer-asr',
                    'title': '🕌 حان الآن موعد صلاة العصر (القاهرة)',
                    'due_at': upcomingDueIso,
                    'status': 'pending',
                    'snooze_count': 0,
                    'pass_count': 0,
                  },
                ],
              }),
            ),
            200,
          );
        }
        if (path.endsWith('/daily-brief')) {
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'period': 'morning',
                'headline': 'صباح الخير يا أحمد ☀️',
                'message': 'يومك قدامك!',
                'checkin_question': 'إيه أهم حاجة النهارده؟',
                'pending_reminders_count': 1,
                'habits_count': 1,
                'top_streak': 7,
                'streak_milestone': '🎉 7 أيام التزام متواصلة! أمي فخورة بيك أوي 💪❤️',
              }),
            ),
            200,
          );
        }
        if (path.endsWith('/insights/weekly')) {
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'insights': {
                  'completed_reminders_7d': 5,
                  'pending_reminders_total': 1,
                  'most_productive_day': 'الثلاثاء',
                  'mood_checkins_7d': 2,
                  'mood_breakdown': {'happy': 2},
                  'average_energy_7d': 4.5,
                  'best_habit_streak': 3,
                  'active_habits_count': 1,
                },
              }),
            ),
            200,
          );
        }
        if (path.endsWith('/moods')) {
          return http.Response(jsonEncode({'moods': []}), 200);
        }
        if (path.endsWith('/consent')) {
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'user': {
                  'id': 'u1',
                  'display_name': 'أحمد',
                  'locale': 'ar_eg',
                  'baseline_role': 'warm_companion',
                  'radar_opt_in': true,
                  'incognito_default': false,
                  'location_consent': true,
                  'user_gender': 'male',
                  'age': 21,
                  'voice_gender': 'male',
                  'terms_accepted_at': '2026-12-12T10:00:00Z',
                },
              }),
            ),
            200,
          );
        }
        if (path.endsWith('/habits')) {
          return http.Response(jsonEncode({'habits': []}), 200);
        }
        return http.Response(jsonEncode({}), 200);
      });

      final apiClient = VirtualMumApiClient(
        baseUrl: 'http://127.0.0.1:8000',
        client: mockHttp,
      );

      // 1. Simplified Onboarding flow
      await tester.pumpWidget(
        VirtualMumApp(
          key: const ValueKey('onboarding'),
          apiClientOverride: apiClient,
          enableNotifications: false,
          enableAmbientMotion: false,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(CosmicAuroraBackdrop), findsOneWidget);
      expect(find.text('Virtual Mum'), findsOneWidget);
      expect(find.text('ابدأ المحادثة'), findsOneWidget);
      expect(find.text('الدخول بحساب Google'), findsOneWidget);
      expect(find.text('لحفظ محادثاتك وتذكيراتك على أجهزتك'), findsOneWidget);
      expect(find.text('خصّص تجربتك — اختياري'), findsOneWidget);
      // Gender addressing & age start visibly; Voice & Tone are tucked inside optional customization
      expect(find.text('ولد 👨'), findsOneWidget);
      expect(find.text('بنت 👩'), findsOneWidget);
      expect(find.text('صوت بنت 👩'), findsNothing);

      final onboardingScroll = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        find.text('خصّص تجربتك — اختياري'),
        200,
        scrollable: onboardingScroll,
      );
      await tester.tap(find.text('خصّص تجربتك — اختياري'));
      await tester.pumpAndSettle();
      expect(find.text('صوت بنت 👩'), findsOneWidget);
      expect(find.text('صوت ولد 👨'), findsOneWidget);
      expect(find.text('وضع العصبي 🔥'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('أؤكد أن عمري 18 عاماً فأكثر'),
        200,
        scrollable: onboardingScroll,
      );
      final age18Switch = find.widgetWithText(
        SwitchListTile,
        'أؤكد أن عمري 18 عاماً فأكثر',
      );
      expect(tester.widget<SwitchListTile>(age18Switch).value, isFalse);

      await tester.scrollUntilVisible(
        find.text('السن:'),
        -250,
        scrollable: onboardingScroll,
      );
      await tester.enterText(find.widgetWithText(TextField, '20'), '11');
      await tester.pump();
      expect(
        find.text('الحد الأدنى للعمر المسموح به هو 13 عاماً (أدخل 13 فأكثر).'),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(
        find.text('13-17'),
        -250,
        scrollable: onboardingScroll,
      );
      await tester.tap(find.text('13-17'));
      await tester.pump();
      await tester.scrollUntilVisible(
        find.text('إقرار موافقة ولي الأمر (13 – 17 عاماً)'),
        200,
        scrollable: onboardingScroll,
      );
      expect(find.text('إقرار موافقة ولي الأمر (13 – 17 عاماً)'), findsOneWidget);

      // 2. Signed-in home shell: Chat customizer sheet, long reply details, reminder confirmation card
      const demoUser = UserProfile(
        id: 'u1',
        displayName: 'أحمد',
        locale: 'ar_eg',
        baselineRole: 'warm_companion',
        radarOptIn: true,
        incognitoDefault: false,
        locationConsent: true,
        email: 'ahmed@gmail.com',
        googleLinked: true,
        notificationEmail: 'ahmed@gmail.com',
        emailNotifications: true,
        ageVerified18: true,
        userGender: 'male',
        age: 21,
        voiceGender: 'female',
        termsAcceptedAt: '2026-12-12T10:00:00Z',
      );

      await tester.pumpWidget(
        VirtualMumApp(
          key: const ValueKey('home'),
          apiClientOverride: apiClient,
          initialUserOverride: demoUser,
          enableNotifications: false,
          enableAmbientMotion: false,
        ),
      );
      await tester.pumpAndSettle();

      // Header keeps customization inside single clean trigger button
      expect(find.text('تخصيص المساعد'), findsOneWidget);
      await tester.tap(find.text('تخصيص المساعد'));
      await tester.pumpAndSettle();
      expect(find.text('الوضع المتخفي (بدون حفظ)'), findsOneWidget);
      expect(find.text('حذف المحادثة'), findsOneWidget);
      await tester.tap(find.text('صوت ولد 👨'));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();

      // Send a prompt -> 3 typing dots -> long-wait tip -> complete with long formatted reply + reminder
      await tester.tap(find.text('فكرني بكرة الساعة 8 أذاكر'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('بيكتبلك...'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      expect(find.textContaining('قد يستغرق الرد وقتاً أطول قليلاً'), findsOneWidget);

      chatCompleter.complete(
        http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'reply':
                  'نبدأ بحاجة صغيرة: اختار درس **واحد** وذاكر 10 دقايق بس.\n'
                  'الخطوة التانية: اقفل الإشعارات المؤقتة واشرب مية جنبك عشان تفضل مركز.\n'
                  'بعد كده خد 5 دقايق راحة حقيقية، ولو حسيت إن المادة تقيلة نقسمها سوا سؤال بسؤال لحد ما تخلصها على مهلك من غير أي توتر أو ضغط على نفسك النهارده.',
              'is_incognito': false,
              'created_reminders': [
                {
                  'id': 'r99',
                  'title': 'مذاكرة الفيزياء',
                  'due_at': DateTime.now()
                      .add(const Duration(minutes: 10))
                      .toIso8601String(),
                  'status': 'pending',
                  'snooze_count': 0,
                  'pass_count': 0,
                },
              ],
              'saved_memories': [],
              'persona_traits': {},
              'retrieved_memory_count': 0,
            }),
          ),
          200,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('**', findRichText: true), findsNothing);
      expect(capturedChatBodies.isNotEmpty, isTrue);
      expect(capturedChatBodies.first['notifications_ready'], isFalse);
      expect(find.text('اعرض التفاصيل'), findsOneWidget);
      await tester.ensureVisible(find.text('اعرض التفاصيل'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('اعرض التفاصيل'));
      await tester.pumpAndSettle();
      expect(find.text('إخفاء التفاصيل'), findsOneWidget);

      // Separated audio button + rich interactive reminder confirmation card
      await tester.ensureVisible(find.text('تعديل الموعد'));
      await tester.pumpAndSettle();
      expect(find.text('استمع للرد (ولد)'), findsOneWidget);
      expect(find.text('تأكيد التذكير'), findsOneWidget);
      expect(find.text('المهمة: مذاكرة الفيزياء', findRichText: true), findsOneWidget);
      expect(find.textContaining('الموعد:', findRichText: true), findsOneWidget);
      expect(find.textContaining('حالة التنبيه:'), findsOneWidget);

      // Test interactive reminder card Edit & Cancel actions
      await tester.tap(find.text('تعديل الموعد'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('حفظ التعديل'));
      await tester.pumpAndSettle();
      expect(patchReminderCalls, 1);

      await tester.ensureVisible(find.text('إلغاء').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('إلغاء').first);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'إلغاء التذكير'));
      await tester.pumpAndSettle();
      expect(deleteReminderCalls, 1);
      expect(find.textContaining('تم إلغاء التذكير:'), findsOneWidget);

      // 3. Task-centered Reminders screen grouped by اليوم / القادمة / المكتملة
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('التذكيرات'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('إعدادات التنبيهات'), findsOneWidget);
      expect(find.text('اليوم'), findsOneWidget);
      expect(find.text('تمت'), findsWidgets);
      expect(find.text('تأجيل'), findsWidgets);
      expect(find.text('المزيد'), findsWidgets);

      final remScroll = find.descendant(
        of: find.byType(RemindersScreen),
        matching: find.byType(Scrollable),
      ).first;
      await tester.scrollUntilVisible(
        find.text('القادمة'),
        220,
        scrollable: remScroll,
      );
      expect(find.text('القادمة'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('المكتملة'),
        220,
        scrollable: remScroll,
      );
      expect(find.text('المكتملة'), findsOneWidget);

      // Open Notification Settings modal sheet (scroll header back into view first)
      await tester.scrollUntilVisible(
        find.text('إعدادات التنبيهات'),
        -220,
        scrollable: remScroll,
      );
      await tester.tap(find.text('إعدادات التنبيهات'));
      await tester.pumpAndSettle();
      expect(find.text('إعدادات التنبيهات والمزامنة'), findsOneWidget);
      expect(find.text('تصدير للتقويم (.ics)'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();

      // 4. Daily Hub subtitle, editable detailed Daily List + Azkar counter
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('يومي'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('خطتك ومهامك لليوم'), findsOneWidget);

      await tester.tap(find.text('+ ضيف مهمة'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(
          TextField,
          'التفاصيل: مثال Unit 1 • Lessons 1+2 + حل 20 سؤال',
        ),
        'Unit 1 • Lessons 1+2',
      );
      await tester.pump();
      final dailyScroll = find.descendant(
        of: find.byType(DailyHubScreen),
        matching: find.byType(Scrollable),
      ).first;
      await tester.scrollUntilVisible(
        find.text('حفظ وتفعيل التذكيرات'),
        120,
        scrollable: dailyScroll,
      );
      await tester.ensureVisible(find.text('حفظ وتفعيل التذكيرات'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('حفظ وتفعيل التذكيرات'));
      await tester.pumpAndSettle();
      expect(saveDailyPlanCalls, 1);

      // Verify Prayer Times card + next prayer countdown + notification toggle
      await tester.scrollUntilVisible(
        find.text('مواقيت الصلاة'),
        120,
        scrollable: dailyScroll,
      );
      await tester.scrollUntilVisible(
        find.text('5:09 ص'),
        120,
        scrollable: dailyScroll,
      );
      expect(find.textContaining('الصلاة القادمة: العصر'), findsOneWidget);
      expect(find.text('بعد ساعة و12 دقيقة'), findsOneWidget);
      expect(find.text('5:09 ص'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('إشعارات أوقات الصلاة 🔔'),
        120,
        scrollable: dailyScroll,
      );
      await tester.ensureVisible(find.text('إشعارات أوقات الصلاة 🔔'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('إشعارات أوقات الصلاة 🔔'));
      await tester.pumpAndSettle();
      expect(savePrayerSettingsCalls, 1);
      expect(find.text('قبل بـ 10 د'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('تصفير العداد'),
        180,
        scrollable: dailyScroll,
      );
      expect(find.text('سبحان الله وبحمده'), findsOneWidget);
      await tester.ensureVisible(find.text('من 100'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('من 100'));
      await tester.pumpAndSettle();
      expect(tapAzkarCalls, 1);
      expect(find.text('1'), findsWidgets);

      await tester.scrollUntilVisible(
        find.text('اسمع رسالة الصباح 🎧'),
        240,
        scrollable: dailyScroll,
      );
      expect(find.text('اسمع رسالة الصباح 🎧'), findsOneWidget);

      // 5. Renamed "معلوماتي" with empty guidance & clear privacy controls
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('معلوماتي'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('شفافية الخصوصية: ما يُحفظ و ما لا يُحفظ'), findsOneWidget);
      expect(find.text('حذف كل المعلومات المحفوظة'), findsOneWidget);
      expect(find.text('إعادة ضبط أسلوب الرد'), findsOneWidget);
      final memScroll = find.descendant(
        of: find.byType(MemoryVaultScreen),
        matching: find.byType(Scrollable),
      ).first;
      await tester.scrollUntilVisible(
        find.text('لسه مفيش معلومات محفوظة. تقدر تضيف تفضيلات تساعدنا نفهمك'),
        250,
        scrollable: memScroll,
      );
      expect(
        find.text('لسه مفيش معلومات محفوظة. تقدر تضيف تفضيلات تساعدنا نفهمك'),
        findsOneWidget,
      );

      // 6. Separated Safety ("الأمان") & Friend Radar ("الرادار")
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('الأمان'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('نظام الطوارئ والنجدة'), findsOneWidget);
      expect(find.text('رادار الأصدقاء والأهداف المشتركة'), findsNothing);

      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('الرادار'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('رادار الأصدقاء والأهداف المشتركة'), findsOneWidget);
      expect(find.text('نظام الطوارئ والنجدة'), findsNothing);

      // 7. Desktop 6-tab NavigationRail
      tester.view.physicalSize = const Size(1280, 820);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        VirtualMumApp(
          key: const ValueKey('desktop'),
          apiClientOverride: apiClient,
          initialUserOverride: demoUser,
          enableNotifications: false,
          enableAmbientMotion: false,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(NavigationRail), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);

      // Verify relative reminder card formatting
      final soonDue = DateTime.now().add(const Duration(minutes: 10)).toIso8601String();
      expect(formatReminderCardTime(soonDue), contains('بعد'));
    },
  );

  testWidgets(
    'Safety/Radar displays loading label and retryable error state clearly',
    (WidgetTester tester) async {
      final blockCompleter = Completer<http.Response>();
      var failCalls = true;

      final errorOrPendingClient = VirtualMumApiClient(
        baseUrl: 'http://127.0.0.1:8000',
        client: MockClient((request) async {
          if (failCalls) {
            return blockCompleter.future;
          }
          return http.Response(jsonEncode({'contacts': []}), 200);
        }),
      );

      const user = UserProfile(
        id: 'u-err',
        displayName: 'نور',
        locale: 'ar_eg',
        baselineRole: 'warm_companion',
        radarOptIn: false,
        incognitoDefault: false,
        locationConsent: false,
        age: 24,
        termsAcceptedAt: '2026-12-12T10:00:00Z',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: SafetySocialScreen(
                apiClient: errorOrPendingClient,
                user: user,
                onUserUpdated: (_) {},
                section: SafetyRadarSection.safety,
                enableGpsLookup: false,
              ),
            ),
          ),
        ),
      );

      // Loading message while waiting
      await tester.pump();
      expect(find.text('بنجهّز إعدادات الأمان…'), findsOneWidget);

      // Complete with network failure -> clear Arabic retry card
      blockCompleter.complete(http.Response('{"detail": "server error"}', 500));
      await tester.pumpAndSettle();
      expect(find.text('تعذر التحميل'), findsOneWidget);
      expect(find.text('حاول مرة أخرى'), findsOneWidget);

      // Tapping retry recovers cleanly
      failCalls = false;
      await tester.tap(find.text('حاول مرة أخرى'));
      await tester.pumpAndSettle();
      expect(find.text('نظام الطوارئ والنجدة'), findsOneWidget);
      expect(find.text('تعذر التحميل'), findsNothing);
    },
  );

  testWidgets(
    'Coherent reply preview preserves two steps and ChatScreen sends notifications_ready=true when enabled',
    (WidgetTester tester) async {
      const twoStepShort =
          'ابدأ معايا بالخطوتين دول:\n'
          '1. افتح درس واحد صغير واقرأ أول صفحة بس من غير ضغط.\n'
          '2. اضبط مؤقت 10 دقايق واشرب مية جنبك عشان تفضل مركز.\n'
          'تحب نبدأ؟';
      expect(shouldCollapseAssistantReply(twoStepShort), isFalse);

      const twoStepWithLongDetail =
          'ابدأ معايا بالخطوتين دول:\n'
          '1. افتح درس واحد صغير واقرأ أول صفحة بس من غير ضغط.\n'
          '2. اضبط مؤقت 10 دقايق واشرب مية جنبك عشان تفضل مركز.\n'
          'بعد ما تخلص الـ 10 دقايق خد راحة خفيفة 5 دقايق ولو لقيت المادة لسه تقيلة عليك ابعتلي عنوان الدرس وأنا هقسّمه معاك حتة بحتة لحد ما تخلصها بالراحة ومن غير أي توتر.';
      expect(shouldCollapseAssistantReply(twoStepWithLongDetail), isTrue);
      final preview = buildCoherentReplyPreview(twoStepWithLongDetail);
      expect(preview, contains('1. افتح درس واحد'));
      expect(preview, contains('2. اضبط مؤقت 10 دقايق'));

      final sentPayloads = <Map<String, dynamic>>[];
      final mockClient = MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/messages')) {
          return http.Response(jsonEncode({'messages': []}), 200);
        }
        if (path.endsWith('/chat/stream')) {
          return http.Response('{"detail": "fallback"}', 501);
        }
        if (path.endsWith('/chat')) {
          sentPayloads.add(jsonDecode(request.body) as Map<String, dynamic>);
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'reply': twoStepWithLongDetail,
                'is_incognito': false,
                'created_reminders': [],
                'saved_memories': [],
                'persona_traits': {},
                'retrieved_memory_count': 0,
              }),
            ),
            200,
          );
        }
        return http.Response(jsonEncode({}), 200);
      });

      final api = VirtualMumApiClient(
        baseUrl: 'http://127.0.0.1:8000',
        client: mockClient,
      );
      const user = UserProfile(
        id: 'u-notif',
        displayName: 'مريم',
        locale: 'ar_eg',
        baselineRole: 'warm_companion',
        radarOptIn: false,
        incognitoDefault: false,
        locationConsent: false,
        userGender: 'female',
        age: 22,
        termsAcceptedAt: '2026-12-12T10:00:00Z',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: ChatScreen(
                apiClient: api,
                user: user,
                onUserUpdated: (_) {},
                onRemindersOrMemoriesUpdated: () {},
                notificationsEnabled: true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('فكرني بكرة الساعة 8 أذاكر'));
      await tester.pumpAndSettle();

      expect(sentPayloads.length, 1);
      expect(sentPayloads.first['notifications_ready'], isTrue);
      expect(
        find.textContaining('1. افتح درس واحد', findRichText: true),
        findsOneWidget,
      );
      expect(
        find.textContaining('2. اضبط مؤقت 10 دقايق', findRichText: true),
        findsOneWidget,
      );
      expect(find.text('اعرض التفاصيل'), findsOneWidget);

      final parsedTurn = ChatTurnResult.fromJson({
        'reply': 'عدّلت التذكير لبعد نص ساعة',
        'is_incognito': false,
        'created_reminders': [],
        'updated_reminders': [
          {
            'id': 'r-upd',
            'title': 'مذاكرة كيمياء',
            'due_at': '2026-12-13T20:30:00+02:00',
            'status': 'pending',
            'snooze_count': 0,
            'pass_count': 0,
          },
        ],
        'deleted_reminder_ids': ['r-old'],
        'saved_memories': [],
        'persona_traits': {},
        'retrieved_memory_count': 1,
      });
      expect(parsedTurn.updatedReminders.length, 1);
      expect(parsedTurn.updatedReminders.first.title, 'مذاكرة كيمياء');
      expect(parsedTurn.deletedReminderIds, ['r-old']);
    },
  );
}
