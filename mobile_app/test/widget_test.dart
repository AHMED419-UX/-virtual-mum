import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:virtual_mum_app/core/api/api_client.dart';
import 'package:virtual_mum_app/core/models/models.dart';
import 'package:virtual_mum_app/core/theme/app_theme.dart';
import 'package:virtual_mum_app/core/utils/arabic_date.dart';
import 'package:virtual_mum_app/core/utils/push_helper.dart';
import 'package:virtual_mum_app/core/widgets/cosmic_backdrop.dart';
import 'package:virtual_mum_app/core/widgets/daily_closure_card.dart';
import 'package:virtual_mum_app/core/widgets/focus_start_sheet.dart';
import 'package:virtual_mum_app/core/widgets/seasonal_ui.dart';
import 'package:virtual_mum_app/core/widgets/task_breakdown_sheet.dart';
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
      expect(
        find.text(
          'أسلوب المحادثة تلقائي: يتكيّف مع طريقتك في الكلام ونبرتك من نفسه ✨',
        ),
        findsOneWidget,
      );
      expect(find.text('وضع العصبي 🔥'), findsNothing);
      expect(find.text('دافئة ورعاية ❤️'), findsNothing);
      // Seasonal toggle button (❄️) & start banner cap present on Onboarding start screen
      expect(find.byType(SeasonToggleButton), findsOneWidget);
      expect(find.byType(SeasonalEdgeCap), findsOneWidget);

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
      expect(find.text('تمت'), findsOneWidget);
      expect(find.text('تأجيل'), findsOneWidget);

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
      expect(find.text('لوحة التذكيرات الذكية'), findsOneWidget);
      expect(find.text('مهام متأخرة'), findsOneWidget);
      expect(find.text('مهام اليوم'), findsOneWidget);
      expect(find.text('مهام قادمة'), findsOneWidget);
      expect(find.text('مهام مكتملة'), findsOneWidget);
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
        find.text('حفظ خطة اليوم'),
        120,
        scrollable: dailyScroll,
      );
      await tester.ensureVisible(find.text('حفظ خطة اليوم'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('حفظ خطة اليوم'));
      await tester.pumpAndSettle();
      expect(saveDailyPlanCalls, 1);

      // Verify secondary Daily Hub sections start collapsed so Daily Plan stays uncluttered, then expand & verify each
      await tester.scrollUntilVisible(
        find.text('مواقيت الصلاة'),
        120,
        scrollable: dailyScroll,
      );
      expect(find.text('5:09 ص'), findsNothing); // Collapsed by default!
      await tester.ensureVisible(find.text('عرض ▾').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('عرض ▾').first); // Expands مواقيت الصلاة
      await tester.pumpAndSettle();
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
        find.text('أذكاري'),
        180,
        scrollable: dailyScroll,
      );
      await tester.ensureVisible(find.text('عرض ▾').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('عرض ▾').first); // Expands أذكاري
      await tester.pumpAndSettle();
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
        find.text('ملخص اليوم الصوتي'),
        220,
        scrollable: dailyScroll,
      );
      await tester.ensureVisible(find.text('عرض ▾').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('عرض ▾').first); // Expands ملخص اليوم الصوتي
      await tester.pumpAndSettle();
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
      expect(find.textContaining('1. Understand'), findsOneWidget);
      expect(find.textContaining('2. Learn'), findsOneWidget);
      expect(find.textContaining('3. Adapt'), findsOneWidget);
      expect(find.textContaining('4. Improve'), findsOneWidget);
      expect(find.text('كيف تتطور؟'), findsOneWidget);
      final memScroll = find.descendant(
        of: find.byType(MemoryVaultScreen),
        matching: find.byType(Scrollable),
      ).first;
      await tester.scrollUntilVisible(
        find.text('لسه مفيش معلومات محفوظة. تقدر تضيف تفضيلات تساعدنا نفهمك'),
        250,
        scrollable: memScroll,
      );
      expect(find.textContaining('المعلومات الشخصية'), findsWidgets);
      expect(find.textContaining('الاهتمامات'), findsWidgets);
      expect(find.textContaining('الأهداف'), findsWidgets);
      expect(find.textContaining('التفضيلات'), findsWidgets);
      expect(find.textContaining('المناسبات المهمة'), findsWidgets);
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
      final safetyScroll = find.descendant(
        of: find.byType(SafetySocialScreen),
        matching: find.byType(Scrollable),
      ).first;
      await tester.scrollUntilVisible(
        find.text('• ما البيانات التي يتم حفظها؟'),
        220,
        scrollable: safetyScroll,
      );
      expect(find.text('• ما البيانات التي يتم حفظها؟'), findsOneWidget);
      expect(find.text('• كيف يتم استخدامها؟'), findsOneWidget);
      expect(find.text('• هل يمكن حذفها؟'), findsOneWidget);
      expect(find.text('• هل مشاركة الموقع اختيارية؟'), findsOneWidget);
      expect(find.text('• كيف يتم تأمين الحساب؟'), findsOneWidget);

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
      addTearDown(tester.view.resetDevicePixelRatio);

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
      // Light pastel is default, and 1-tap theme toggle switches to Dark and back cleanly
      expect(
        Theme.of(tester.element(find.byType(NavigationRail))).brightness,
        Brightness.light,
      );
      await tester.tap(find.byIcon(Icons.dark_mode_rounded));
      await tester.pumpAndSettle();
      expect(
        Theme.of(tester.element(find.byType(NavigationRail))).brightness,
        Brightness.dark,
      );
      await tester.tap(find.byIcon(Icons.light_mode_rounded));
      await tester.pumpAndSettle();
      expect(
        Theme.of(tester.element(find.byType(NavigationRail))).brightness,
        Brightness.light,
      );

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

  testWidgets(
    'Stage 1: Queue prevents message loss, Help-Me-Start shrinks steps, Focus restores timestamp math, and Snooze updates without duplicate',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final firstCompleter = Completer<http.Response>();
      var chatCalls = 0;
      var failSecondCall = false;
      final capturedBodies = <Map<String, dynamic>>[];
      final capturedActionBodies = <Map<String, dynamic>>[];
      final focusActions = <String>[];
      var duplicateReminderCreates = 0;

      final nowUtc = DateTime.now().toUtc();
      final futureTarget = nowUtc.add(const Duration(minutes: 8));
      Map<String, dynamic>? activeSessionPayload;

      final mockClient = MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/messages')) {
          return http.Response(jsonEncode({'messages': []}), 200);
        }
        if (path.endsWith('/chat/stream')) {
          return http.Response('{"detail": "fallback"}', 501);
        }
        if (path.endsWith('/chat')) {
          chatCalls++;
          capturedBodies.add(jsonDecode(request.body) as Map<String, dynamic>);
          if (chatCalls == 1) {
            return firstCompleter.future;
          }
          if (failSecondCall) {
            return http.Response('{"detail": "temp network fail"}', 503);
          }
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'reply': 'استلمت رسالتك التانية بعد الطابور بنجاح!',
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
        if (path.endsWith('/help-start')) {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final isShrink = body['shrink'] == true;
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'needs_task': false,
                'task_title': 'مذاكرة فيزياء',
                'step_text': isShrink
                    ? 'افتح الكتاب واقرأ عنوان الدرس لمدة دقيقتين فقط.'
                    : 'اقرأ أول صفحة من مذاكرة فيزياء لمدة 5 دقايق.',
                'suggested_minutes': isShrink ? 2 : 5,
                'source_type': 'chat',
                'shrink_level': isShrink ? 1 : 0,
                'candidates': [],
              }),
            ),
            200,
          );
        }
        if (path.endsWith('/focus-sessions/active')) {
          return http.Response.bytes(
            utf8.encode(jsonEncode({'session': activeSessionPayload})),
            200,
          );
        }
        if (path.endsWith('/focus-sessions') && request.method == 'POST') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          activeSessionPayload = {
            'id': 'fs-1',
            'user_id': 'u-s1',
            'task_title': body['task_title'],
            'source_type': body['source_type'] ?? 'chat',
            'step_text': body['step_text'],
            'duration_minutes': body['duration_minutes'] ?? 5,
            'status': 'active',
            'started_at': nowUtc.toIso8601String(),
            'target_ends_at': futureTarget.toIso8601String(),
            'remaining_seconds': 480,
            'expired_while_away': false,
          };
          return http.Response.bytes(
            utf8.encode(jsonEncode({'session': activeSessionPayload})),
            200,
          );
        }
        if (path.contains('/focus-sessions/fs-1') && request.method == 'PATCH') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final act = (body['action'] ?? '').toString();
          focusActions.add('$act:${body['outcome'] ?? ''}');
          if (act == 'pause' && activeSessionPayload != null) {
            activeSessionPayload = {
              ...activeSessionPayload!,
              'status': 'paused',
              'paused_at': nowUtc.toIso8601String(),
              'remaining_seconds': 480,
            };
          } else if (act == 'resume' && activeSessionPayload != null) {
            activeSessionPayload = {
              ...activeSessionPayload!,
              'status': 'active',
              'paused_at': null,
              'remaining_seconds': 480,
            };
          } else if (act == 'finish') {
            final finished = {
              ...?activeSessionPayload,
              'status': 'completed',
              'outcome': body['outcome'],
              'remaining_seconds': 0,
            };
            activeSessionPayload = null;
            return http.Response.bytes(
              utf8.encode(jsonEncode({'session': finished})),
              200,
            );
          }
          return http.Response.bytes(
            utf8.encode(jsonEncode({'session': activeSessionPayload})),
            200,
          );
        }
        if (path.endsWith('/reminders') && request.method == 'POST') {
          duplicateReminderCreates++;
          return http.Response(jsonEncode({'reminder': {}}), 200);
        }
        if (path.endsWith('/reminders') && request.method == 'GET') {
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'reminders': [
                  {
                    'id': 'rem-snooze-1',
                    'title': 'مراجعة الفصل التاني',
                    'due_at': DateTime.now()
                        .add(const Duration(minutes: 20))
                        .toIso8601String(),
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
        if (path.endsWith('/reminders/rem-snooze-1/action')) {
          capturedActionBodies
              .add(jsonDecode(request.body) as Map<String, dynamic>);
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'reminder': {
                  'id': 'rem-snooze-1',
                  'title': 'مراجعة الفصل التاني',
                  'due_at': DateTime.now()
                      .add(const Duration(minutes: 50))
                      .toIso8601String(),
                  'status': 'snoozed',
                  'snooze_count': 1,
                  'pass_count': 0,
                },
                'followup_suggestion': null,
                'notification_note':
                    'تم حفظ التأجيل. فعّل الإشعارات عشان يوصلك التنبيه في الموعد الجديد.',
                'notifications_ready': false,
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
        id: 'u-s1',
        displayName: 'طارق',
        locale: 'ar_eg',
        baselineRole: 'warm_companion',
        radarOptIn: false,
        incognitoDefault: false,
        locationConsent: false,
        userGender: 'male',
        age: 22,
        termsAcceptedAt: '2026-12-12T10:00:00Z',
      );
      final focusController = FocusSessionController(
        apiClient: api,
        userId: user.id,
      );
      addTearDown(focusController.dispose);

      // 1. Test Chat message queuing while first turn is still loading (no silent drop!)
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: Column(
                children: [
                  Builder(
                    builder: (bannerCtx) => FocusActiveBanner(
                      controller: focusController,
                      onOpenSheet: () => showFocusSessionSheet(
                        context: bannerCtx,
                        focusController: focusController,
                        apiClient: api,
                        userId: user.id,
                      ),
                    ),
                  ),
                  Expanded(
                    child: ChatScreen(
                      apiClient: api,
                      user: user,
                      onRemindersOrMemoriesUpdated: () {},
                      focusController: focusController,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'الرسالة الأولى');
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump(const Duration(milliseconds: 100));

      // Submit second message while first is still waiting
      await tester.enterText(find.byType(TextField), 'الرسالة التانية المجدولة');
      await tester.tap(find.byIcon(Icons.schedule_send_rounded));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.textContaining('رسالتك في قائمة الانتظار (1)'), findsOneWidget);

      firstCompleter.complete(
        http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'reply': 'رد الرسالة الأولى تمام!',
              'is_incognito': false,
              'created_reminders': [],
              'saved_memories': [],
              'persona_traits': {},
              'retrieved_memory_count': 0,
            }),
          ),
          200,
        ),
      );
      await tester.pumpAndSettle();

      expect(capturedBodies.length, 2);
      expect(capturedBodies[0]['message'], 'الرسالة الأولى');
      expect(capturedBodies[1]['message'], 'الرسالة التانية المجدولة');
      expect(capturedBodies[0]['client_request_id'], isNotNull);
      expect(
        capturedBodies[0]['client_request_id'] !=
            capturedBodies[1]['client_request_id'],
        isTrue,
      );
      expect(
        find.textContaining('استلمت رسالتك التانية بعد الطابور بنجاح',
            findRichText: true),
        findsOneWidget,
      );

      // Failed turn preserves draft + exposes retry button with identical client_request_id
      failSecondCall = true;
      await tester.enterText(find.byType(TextField), 'رسالة هتتفشل مؤقتا');
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pumpAndSettle();
      expect(find.text('إعادة المحاولة'), findsOneWidget);
      final failedReqId = capturedBodies.last['client_request_id'];

      failSecondCall = false;
      await tester.tap(find.text('إعادة المحاولة'));
      await tester.pumpAndSettle();
      expect(capturedBodies.last['client_request_id'], failedReqId);

      // 2. Test «ساعدني أبدأ ⚡» -> step preview -> «صغّر الخطوة» -> «ابدأ جلسة تركيز» -> FocusActiveBanner
      await tester.tap(find.text('ساعدني أبدأ ⚡'));
      await tester.pumpAndSettle();
      expect(find.textContaining('المهمة: مذاكرة فيزياء'), findsOneWidget);
      expect(find.textContaining('اقرأ أول صفحة'), findsOneWidget);
      expect(find.text('5 د (مقترحة)'), findsOneWidget);
      expect(find.text('10 د'), findsOneWidget);
      expect(find.text('25 د'), findsOneWidget);
      expect(find.text('صغّر الخطوة'), findsOneWidget);
      expect(find.text('غيّر المهمة'), findsOneWidget);

      // Verify easy duration change 5 -> 10 before launching, plus shrink step
      await tester.tap(find.text('10 د'));
      await tester.pumpAndSettle();
      expect(find.text('ابدأ جلسة تركيز (10 د)'), findsOneWidget);

      await tester.tap(find.text('صغّر الخطوة'));
      await tester.pumpAndSettle();
      expect(find.textContaining('لمدة دقيقتين فقط'), findsOneWidget);

      await tester.ensureVisible(find.textContaining('ابدأ جلسة تركيز'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('ابدأ جلسة تركيز'));
      await tester.pumpAndSettle();
      expect(find.text('إيقاف مؤقت'), findsOneWidget);
      expect(find.text('خلصت ✅'), findsOneWidget);
      expect(find.text('محتاج وقت كمان'), findsOneWidget);
      expect(find.text('ما قدرتش أبدأ — صغّر الخطوة'), findsOneWidget);

      // Pause -> Resume -> onAppResumed() -> Close -> persistent FocusActiveBanner
      await tester.tap(find.text('إيقاف مؤقت'));
      await tester.pumpAndSettle();
      expect(find.text('استكمال'), findsOneWidget);
      await tester.tap(find.text('استكمال'));
      await tester.pumpAndSettle();
      expect(find.text('إيقاف مؤقت'), findsOneWidget);
      await focusController.onAppResumed();
      await tester.pump();

      await tester.tap(find.byIcon(Icons.close_rounded).last);
      await tester.pumpAndSettle();
      expect(find.textContaining('جلسة تركيز شغالة'), findsOneWidget);

      // Verify end outcomes: 'محتاج وقت كمان', 'ما قدرتش أبدأ', 'خلصت ✅'
      await tester.tap(find.textContaining('جلسة تركيز شغالة'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('محتاج وقت كمان'));
      await tester.pumpAndSettle();
      expect(focusActions, contains('pause:'));
      expect(focusActions, contains('resume:'));
      expect(focusActions, contains('finish:need_more_time'));

      await tester.tap(find.text('ابدأ الجلسة الآن (10 د)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('ما قدرتش أبدأ — صغّر الخطوة'));
      await tester.pumpAndSettle();
      expect(focusActions, contains('finish:could_not_start'));
      expect(find.textContaining('لمدة دقيقتين فقط'), findsOneWidget);

      await tester.tap(find.textContaining('ابدأ جلسة تركيز'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('خلصت ✅'));
      await tester.pumpAndSettle();
      expect(focusActions, contains('finish:done'));
      expect(focusController.hasActiveOrPaused, isFalse);

      // Confirm model timestamp pause/resume invariant math directly
      final baseT = DateTime.utc(2026, 12, 13, 18, 0, 0);
      final pausedSess = FocusSessionModel(
        id: 'fs-math',
        userId: 'u-s1',
        taskTitle: 'رياضيات',
        sourceType: 'chat',
        durationMinutes: 10,
        status: 'paused',
        startedAt: baseT.toIso8601String(),
        pausedAt: baseT.add(const Duration(minutes: 2)).toIso8601String(),
        targetEndsAt: baseT.add(const Duration(minutes: 10)).toIso8601String(),
        remainingSeconds: 480,
      );
      expect(
        pausedSess.computeLiveRemainingSeconds(
          nowUtc: baseT.add(const Duration(minutes: 20)),
        ),
        480,
      );

      // 3. Test RemindersScreen primary actions (تمت / تأجيل / ساعدني أبدأ) & Snooze updates same reminder cleanly
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: RemindersScreen(
                apiClient: api,
                user: user,
                focusController: focusController,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('تمت'), findsOneWidget);
      expect(find.text('تأجيل'), findsOneWidget);
      expect(find.text('ساعدني أبدأ'), findsOneWidget);

      await tester.tap(find.text('تأجيل'));
      await tester.pumpAndSettle();
      expect(
        find.text('التأجيل بيحدّث نفس التذكير بدون إنشاء نسخة مكررة.'),
        findsOneWidget,
      );
      await tester.tap(find.text('+30 دقيقة'));
      await tester.pumpAndSettle();
      expect(capturedActionBodies.length, 1);
      expect(capturedActionBodies.first['action'], 'snooze');
      expect(capturedActionBodies.first['snooze_minutes'], 30);
      expect(duplicateReminderCreates, 0);
    },
  );

  testWidgets(
    'Stage 2 & Stage 3: Daily plan draft/rollover, Recurring series scopes, Independent preferences, and Weekly review',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      var savePlanCalls = 0;
      var rolloverCalls = 0;
      var recurringCreateCalls = 0;
      final seriesScopes = <String>[];
      final prefPayloads = <Map<String, dynamic>>[];

      http.Response jsonBytes(Map<String, dynamic> data, [int status = 200]) =>
          http.Response.bytes(utf8.encode(jsonEncode(data)), status);

      final userMap = <String, dynamic>{
        'id': 'u-s2',
        'display_name': 'طارق',
        'locale': 'ar_eg',
        'baseline_role': 'calm_organizer',
        'radar_opt_in': false,
        'incognito_default': false,
        'location_consent': false,
        'user_gender': 'male',
        'voice_gender': 'female',
        'allow_nicknames': false,
        'response_length_pref': 'concise',
        'preferred_focus_windows': '18:00 - 20:00',
        'quiet_hours_start': '23:00',
        'quiet_hours_end': '07:00',
        'weekly_review_enabled': true,
        'created_at': '2026-12-13T10:00:00Z',
      };

      final client = MockClient((req) async {
        final p = req.url.path;
        if (req.method == 'GET' && p == '/users/u-s2/messages') {
          return jsonBytes({'messages': []});
        }
        if (req.method == 'POST' && p == '/chat') {
          return jsonBytes({
            'reply': 'جهزت مسودة خطة اليوم والتفضيل للمراجعة.',
            'is_incognito': false,
            'created_reminders': [],
            'updated_reminders': [],
            'deleted_reminder_ids': [],
            'plan_draft': {
              'plan_date': '2026-12-16',
              'summary_note': 'أولويتين بدون إضافة تذكيرات تلقائية',
              'auto_saved': false,
              'items': [
                {
                  'category': 'مذاكرة',
                  'details': 'مراجعة الفصل الأول',
                  'remind_enabled': false,
                  'item_status': 'unscheduled',
                },
                {
                  'category': 'شغل',
                  'details': 'مكالمة العميل',
                  'remind_at_time': '17:00',
                  'remind_enabled': true,
                  'item_status': 'scheduled',
                },
              ],
            },
            'preference_suggestion': {
              'preference_key': 'response_length_pref',
              'preference_value': 'concise',
              'display_label_ar': 'ردود قصيرة ومختصرة',
              'question_ar': 'تحب أحفظ التفضيل ده؟',
            },
            'saved_memories': [],
            'persona_traits': {'humor_level': 2, 'formality_level': 2},
            'retrieved_memory_count': 0,
            'email_notifications': [],
          });
        }
        if (req.method == 'GET' && p == '/users/u-s2/daily-brief') {
          return jsonBytes({
            'period': 'morning',
            'headline': 'صباح الخير',
            'message': 'يوم منظم',
            'checkin_question': 'إيه أول خطوة؟',
            'pending_reminders_count': 1,
            'habits_count': 0,
            'top_streak': 0,
          });
        }
        if (req.method == 'GET' && p == '/users/u-s2/insights/weekly') {
          return jsonBytes({
            'insights': {
              'weekly_review_enabled': userMap['weekly_review_enabled'],
              'completed_reminders_7d': 3,
              'completed_plan_items_7d': 1,
              'snoozed_reminders_7d': 2,
              'total_snoozes_7d': 4,
              'focus_sessions_7d': 2,
              'focus_minutes_7d': 20,
              'pending_reminders_total': 1,
              'most_productive_day': 'الأحد',
              'mood_checkins_7d': 2,
              'mood_breakdown': {},
              'average_energy_7d': 4.0,
              'best_habit_streak': 0,
              'active_habits_count': 0,
              'insufficient_data': false,
              'gentle_suggestion':
                  'المهام الطويلة اتأجلت أكتر الأسبوع ده؛ تحب نجرب تقسيمها لخطوات أصغر؟',
            },
          });
        }
        if (req.method == 'GET' && p == '/users/u-s2/moods') {
          return jsonBytes({'moods': []});
        }
        if (req.method == 'GET' && p == '/users/u-s2/habits') {
          return jsonBytes({'habits': []});
        }
        if (req.method == 'GET' && p == '/users/u-s2/prayer-times') {
          return jsonBytes({
            'local_date': '2026-12-16',
            'prayers': [],
            'settings': {'notify_enabled': false, 'lead_minutes': 0},
            'cities': [],
            'synced_reminders': [],
          });
        }
        if (req.method == 'GET' && p == '/users/u-s2/daily-plan') {
          return jsonBytes({
            'plan_date': '2026-12-16',
            'items': [
              {
                'id': 'dp-1',
                'plan_date': '2026-12-16',
                'category': 'مذاكرة',
                'details': 'درس أولوية 1',
                'remind_enabled': false,
                'is_done': false,
                'item_status': 'unscheduled',
                'position': 0,
              },
              {
                'id': 'dp-2',
                'plan_date': '2026-12-16',
                'category': 'شغل',
                'details': 'درس أولوية 2',
                'remind_at_time': '19:00',
                'remind_enabled': true,
                'is_done': false,
                'item_status': 'scheduled',
                'position': 1,
              },
              {
                'id': 'dp-3',
                'plan_date': '2026-12-16',
                'category': 'رياضة',
                'details': 'أولوية 3',
                'remind_enabled': false,
                'is_done': true,
                'item_status': 'done',
                'position': 2,
              },
              {
                'id': 'dp-4',
                'plan_date': '2026-12-16',
                'category': 'قراءة',
                'details': 'أولوية 4 إضافية',
                'remind_enabled': false,
                'is_done': false,
                'item_status': 'unscheduled',
                'position': 3,
              },
            ],
            'azkar': [],
          });
        }
        if (req.method == 'PUT' && p == '/users/u-s2/daily-plan') {
          savePlanCalls++;
          return jsonBytes({'plan_date': '2026-12-16', 'items': [], 'azkar': []});
        }
        if (req.method == 'POST' && p == '/users/u-s2/daily-plan/items/dp-1/rollover') {
          rolloverCalls++;
          return jsonBytes({
            'item': {
              'id': 'dp-1',
              'plan_date': '2026-12-17',
              'category': 'مذاكرة',
              'details': 'درس أولوية 1',
              'remind_enabled': false,
              'is_done': false,
              'item_status': 'unscheduled',
            },
          });
        }
        if (req.method == 'GET' && p == '/users/u-s2/reminders') {
          return jsonBytes({
            'reminders': [
              {
                'id': 'rec-1',
                'title': 'شرب ماء',
                'due_at': '2026-12-16T07:00:00+02:00',
                'status': 'pending',
                'snooze_count': 0,
                'pass_count': 0,
                'recurrence_rule': {
                  'freq': 'daily',
                  'days': ['sat', 'sun', 'mon', 'tue', 'wed', 'thu', 'fri'],
                  'time_hhmm': '07:00',
                },
                'recurrence_description': 'كل يوم الساعة 7:00 ص',
                'recurrence_series_id': 'ser-1',
                'recurrence_paused': false,
              },
            ],
          });
        }
        if (req.method == 'POST' && p == '/reminders/recurring') {
          recurringCreateCalls++;
          return jsonBytes({
            'reminder': {
              'id': 'rec-2',
              'title': 'أذكار المساء',
              'due_at': '2026-12-16T19:00:00+02:00',
              'status': 'pending',
              'snooze_count': 0,
              'pass_count': 0,
              'recurrence_rule': {'freq': 'daily', 'time_hhmm': '19:00'},
              'recurrence_description': 'كل يوم الساعة 7:00 م',
              'recurrence_series_id': 'ser-2',
            },
            'recurrence_description': 'كل يوم الساعة 7:00 م',
          });
        }
        if (req.method == 'PATCH' && p == '/reminders/rec-1/series') {
          final b = jsonDecode(req.body) as Map<String, dynamic>;
          seriesScopes.add(b['scope'] as String);
          return jsonBytes({
            'reminder': {
              'id': 'rec-1',
              'title': 'شرب ماء',
              'due_at': '2026-12-16T07:00:00+02:00',
              'status': 'pending',
              'snooze_count': 0,
              'pass_count': 0,
              'recurrence_rule': {'freq': 'daily', 'time_hhmm': '07:00'},
              'recurrence_description': 'كل يوم الساعة 7:00 ص',
              'recurrence_series_id': 'ser-1',
            },
            'affected_count': 1,
          });
        }
        if (req.method == 'PATCH' && p == '/users/u-s2/preferences') {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          prefPayloads.add(body);
          if (body.containsKey('weekly_review_enabled')) {
            userMap['weekly_review_enabled'] = body['weekly_review_enabled'];
          }
          if (body.containsKey('clear_quiet_hours') &&
              body['clear_quiet_hours'] == true) {
            userMap['quiet_hours_start'] = null;
            userMap['quiet_hours_end'] = null;
          }
          if (body.containsKey('response_length_pref')) {
            userMap['response_length_pref'] = body['response_length_pref'];
          }
          return jsonBytes({'user': userMap});
        }
        if (req.method == 'GET' && p == '/users/u-s2/persona') {
          return jsonBytes({
            'user_id': 'u-s2',
            'baseline_role': 'calm_organizer',
            'traits': {'response_length': 'concise', 'humor_level': 2, 'formality_level': 2},
            'interaction_count': 3,
            'updated_at': '2026-12-13T10:00:00Z',
          });
        }
        if (req.method == 'GET' && p == '/users/u-s2/memories') {
          return jsonBytes({'memories': []});
        }
        return jsonBytes({'ok': true});
      });

      final api = VirtualMumApiClient(
        baseUrl: 'http://localhost:8000',
        client: client,
      );
      var currentUser = UserProfile.fromJson(userMap);

      // 1. Chat: Plan draft card & Preference suggestion card require explicit approval on phone viewport (390x844)
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: ChatScreen(
                apiClient: api,
                user: currentUser,
                onUserUpdated: (u) => currentUser = u,
                onRemindersOrMemoriesUpdated: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextField, 'اكتب رسالتك أو طلب التذكير...'),
        'اعمل لي خطة يوم',
      );
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pumpAndSettle();

      // Draft rendered BEFORE any PUT /daily-plan call & Preference card asks before saving!
      expect(find.textContaining('مسودة خطة اليوم'), findsOneWidget);
      expect(find.text('تحب أحفظ التفضيل ده؟'), findsOneWidget);
      expect(savePlanCalls, 0);
      expect(prefPayloads, isEmpty);

      await tester.ensureVisible(find.text('اعتماد وحفظ الخطة'));
      await tester.tap(find.text('اعتماد وحفظ الخطة'));
      await tester.pumpAndSettle();
      expect(savePlanCalls, 1);

      await tester.ensureVisible(find.text('احفظ التفضيل'));
      await tester.tap(find.text('احفظ التفضيل'));
      await tester.pumpAndSettle();
      expect(prefPayloads.length, 1);

      // 2. DailyHubScreen: 3 priorities by default + explicit status badges + Rollover + Stage 3 Weekly Review
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: DailyHubScreen(
                apiClient: api,
                user: currentUser,
                onUserUpdated: (u) => currentUser = u,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Scroll to Weekly Review section in DailyHubScreen
      final dScroll = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        find.text('عرض باقي المهام (1)'),
        120,
        scrollable: dScroll,
      );
      expect(find.text('عرض باقي المهام (1)'), findsOneWidget);
      expect(find.text('○ مهمة بلا موعد'), findsOneWidget);
      expect(find.text('✓ مكتملة'), findsOneWidget);

      await tester.tap(find.text('عرض باقي المهام (1)'));
      await tester.pumpAndSettle();
      expect(find.text('عرض أهم 3 فقط'), findsOneWidget);

      // Test Rollover of incomplete unscheduled item without stigma
      await tester.ensureVisible(find.text('نقل ليوم آخر').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('نقل ليوم آخر').first);
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('غدًا'));
      await tester.pumpAndSettle();
      expect(rolloverCalls, 1);

      await tester.scrollUntilVisible(
        find.text('المراجعة الأسبوعية (اختيارية)'),
        220,
        scrollable: dScroll,
      );
      expect(find.text('المراجعة الأسبوعية (اختيارية)'), findsOneWidget);
      expect(
        find.textContaining('المهام الطويلة اتأجلت أكتر الأسبوع ده'),
        findsOneWidget,
      );

      // 3. RemindersScreen: Recurring badge + Preview before save + Series scope edit
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: RemindersScreen(
                apiClient: api,
                user: currentUser,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('🔁 كل يوم الساعة 7:00 ص'), findsOneWidget);

      await tester.tap(find.byTooltip('المزيد').first);
      await tester.pumpAndSettle();
      expect(find.text('تعديل هذه المرة فقط'), findsOneWidget);
      expect(find.text('تعديل السلسلة كلها'), findsOneWidget);
      await tester.tap(find.text('تعديل هذه المرة فقط'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('حفظ التعديل'));
      await tester.pumpAndSettle();
      expect(seriesScopes, ['this_only']);

      // Test Add Recurring preview before confirm
      await tester.tap(find.text('جديد'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'عنوان المهمة'),
        'أذكار المساء',
      );
      await tester.tap(find.text('تذكير متكرر 🔁'));
      await tester.pumpAndSettle();
      expect(find.textContaining('معاينة القاعدة: كل يوم الساعة'), findsOneWidget);
      expect(recurringCreateCalls, 0);
      await tester.tap(find.text('تأكيد وحفظ التكرار'));
      await tester.pumpAndSettle();
      expect(recurringCreateCalls, 1);

      // 4. MemoryVaultScreen: Independent addressing & preference delete
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: MemoryVaultScreen(
                apiClient: api,
                user: currentUser,
                onUserUpdated: (u) => currentUser = u,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final mvScroll = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        find.text('طريقة مخاطبتك (مستقلة تمامًا عن صوت المساعد):'),
        150,
        scrollable: mvScroll,
      );
      expect(
        find.text('طريقة مخاطبتك (مستقلة تمامًا عن صوت المساعد):'),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(
        find.text('من 23:00 إلى 07:00'),
        150,
        scrollable: mvScroll,
      );
      expect(find.text('من 23:00 إلى 07:00'), findsOneWidget);
      // Independent delete on quiet hours
      await tester.ensureVisible(find.byTooltip('حذف التفضيل').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('حذف التفضيل').last);
      await tester.pumpAndSettle();
      expect(
        prefPayloads.any((p) => p['clear_quiet_hours'] == true),
        isTrue,
      );

      // 5. Verify non-JSON HTML 404/502 response converts to friendly Arabic error (NEVER raw FormatException)
      final badApi = VirtualMumApiClient(
        baseUrl: 'http://localhost:8000',
        client: MockClient(
          (_) async => http.Response('The page could not be found\n\nNOT_FOUND', 404),
        ),
      );
      Object? caughtErr;
      try {
        await badApi.startFocusSession(userId: 'u-s2', taskTitle: 'تجربة', durationMinutes: 5);
      } catch (e) {
        caughtErr = e;
      }
      expect(caughtErr, isA<ApiException>());
      final uiMsg = friendlyUiError(caughtErr!);
      expect(uiMsg.contains('FormatException'), isFalse);
      expect(uiMsg.contains('غير متاحة'), isTrue);
    },
  );

  testWidgets(
    'Performance & Resilience: request cancellation preserves draft, HTML content-type safe error, SSE delta isolation, and Focus 1s ticker isolation',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      // 1. HTML Content-Type 502 error produces clean Arabic UI error without FormatException/HTML leak
      final htmlApi = VirtualMumApiClient(
        baseUrl: 'http://localhost:8000',
        client: MockClient(
          (_) async => http.Response(
            '<html><body>502 Bad Gateway</body></html>',
            502,
            headers: {'content-type': 'text/html; charset=utf-8'},
          ),
        ),
      );
      Object? htmlErr;
      try {
        await htmlApi.health();
      } catch (e) {
        htmlErr = e;
      }
      expect(htmlErr, isA<ApiException>());
      final cleanErr = friendlyUiError(htmlErr!);
      expect(cleanErr.contains('<html>'), isFalse);
      expect(cleanErr.contains('FormatException'), isFalse);

      // 2. FocusSessionController updates remainingSecondsNotifier every 1s WITHOUT rebuilding outer ListenableBuilder
      final nowUtc = DateTime.now().toUtc();
      final activeSince = nowUtc.toIso8601String();
      final endsAt = nowUtc.add(const Duration(minutes: 5)).toIso8601String();
      final focusApi = VirtualMumApiClient(
        baseUrl: 'http://localhost:8000',
        client: MockClient((req) async {
          if (req.url.path == '/focus-sessions') {
            return http.Response(
              jsonEncode({
                'session': {
                  'id': 'fs-iso-1',
                  'user_id': 'u-iso',
                  'task_title': 'مذاكرة مركزة',
                  'duration_minutes': 5,
                  'status': 'active',
                  'started_at': activeSince,
                  'target_ends_at': endsAt,
                  'remaining_seconds': 300,
                  'accumulated_active_seconds': 0,
                },
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response('{"ok": true}', 200);
        }),
      );
      final focusCtrl = FocusSessionController(apiClient: focusApi, userId: 'u-iso');

      var outerBuilds = 0;
      var countdownBuilds = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListenableBuilder(
              listenable: focusCtrl,
              builder: (context, _) {
                outerBuilds++;
                return ValueListenableBuilder<int>(
                  valueListenable: focusCtrl.remainingSecondsNotifier,
                  builder: (context, secs, _) {
                    countdownBuilds++;
                    return Text('sec=$secs');
                  },
                );
              },
            ),
          ),
        ),
      );
      await focusCtrl.startSession(taskTitle: 'مذاكرة مركزة', durationMinutes: 5);
      await tester.pump();
      final buildsAfterStart = outerBuilds;
      final countdownAfterStart = countdownBuilds;
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 1150)));
      await tester.pump(const Duration(seconds: 2));
      expect(outerBuilds, buildsAfterStart);
      expect(countdownBuilds, greaterThan(countdownAfterStart));
      focusCtrl.dispose();

      // 3. Cancelling an in-flight chat request via «إلغاء الطلب» unlocks UI and preserves user draft
      final hangCompleter = Completer<http.Response>();
      final user = UserProfile.fromJson({
        'id': 'u-cancel',
        'display_name': 'طارق',
        'locale': 'ar_eg',
        'baseline_role': 'warm_companion',
        'radar_opt_in': false,
        'incognito_default': false,
        'location_consent': false,
        'created_at': '2026-12-13T10:00:00Z',
      });
      final chatApi = VirtualMumApiClient(
        baseUrl: 'http://localhost:8000',
        client: MockClient((req) async {
          if (req.url.path.endsWith('/messages')) {
            return http.Response('{"messages": []}', 200);
          }
          if (req.url.path.endsWith('/chat/stream')) {
            return hangCompleter.future;
          }
          return hangCompleter.future;
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: ChatScreen(
                apiClient: chatApi,
                user: user,
                onRemindersOrMemoriesUpdated: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'اكتب رسالتك أو طلب التذكير...'),
        'مسودتي المهمة قبل الإلغاء',
      );
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      expect(find.text('إلغاء الطلب'), findsOneWidget);
      await tester.tap(find.text('إلغاء الطلب'));
      await tester.pump();
      await tester.pump();
      expect(find.text('إلغاء الطلب'), findsNothing);
      final field = tester.widget<TextField>(
        find.widgetWithText(TextField, 'اكتب رسالتك أو طلب التذكير...'),
      );
      expect(field.controller?.text, 'مسودتي المهمة قبل الإلغاء');
      expect(find.byType(BackdropFilter), findsNothing);

      // 4. Push error classification never leaks raw JS AbortError and dark SnackBar theme is floating
      final pushBlockedLocal = pushErrorFeedback(
        'AbortError: Registration failed - push service error',
        localReady: true,
      );
      expect(pushBlockedLocal, isNot(contains('AbortError')));
      expect(pushBlockedLocal, isNot(contains('Registration failed')));
      expect(pushBlockedLocal, contains('Brave'));
      expect(pushErrorFeedback('push_service_blocked'), isNotEmpty);
      expect(pushErrorFeedback('denied'), contains('سماح'));
      expect(pushErrorFeedback('ios_homescreen'), contains('iPhone'));
      expect(pushErrorFeedback('weird_unknown_reason'), isNot(contains('weird_unknown_reason')));

      final theme = AppTheme.darkTheme();
      expect(theme.snackBarTheme.behavior, SnackBarBehavior.floating);
      expect(theme.snackBarTheme.backgroundColor, AppTheme.cardElevated);
    },
  );

  testWidgets(
    'Chat delivery states, editable retry, toggleable suggestions, structured focus_start 1-tap launch, and mobile RTL fit',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final chatCompleter = Completer<http.Response>();
      var chatCalls = 0;
      var focusStartCalls = 0;
      var failNextChat = false;

      final api = VirtualMumApiClient(
        baseUrl: 'http://localhost:8000',
        client: MockClient((req) async {
          final path = req.url.path;
          if (path.endsWith('/messages')) {
            return http.Response('{"messages": []}', 200);
          }
          if (path.endsWith('/chat/stream')) {
            return http.Response('{"detail": "use /chat fallback"}', 501);
          }
          if (path.endsWith('/chat')) {
            chatCalls++;
            if (chatCalls == 1) {
              return chatCompleter.future;
            }
            if (failNextChat) {
              return http.Response('{"detail": "Temporary outage"}', 503);
            }
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'reply': 'تمام، جرب تبدأ بفتح أول صفحتين بس لمدة 5 دقايق.',
                  'is_incognito': false,
                  'detected_intent': 'focus_start',
                  'structured_actions': [
                    {
                      'type': 'focus_start',
                      'task': 'مراجعة الفيزياء',
                      'duration': 5,
                      'label': 'ابدأ جلسة تركيز (5 د)',
                      'status': 'ready',
                    },
                  ],
                  'created_reminders': [],
                  'saved_memories': [],
                  'persona_traits': {},
                  'retrieved_memory_count': 0,
                }),
              ),
              200,
            );
          }
          if (path.endsWith('/focus-sessions') && req.method == 'POST') {
            focusStartCalls++;
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'session': {
                    'id': 'foc-1tap',
                    'user_id': 'u-ux',
                    'task_title': 'مراجعة الفيزياء',
                    'step_text': 'افتح مراجعة الفيزياء واشتغل 5 دقايق بهدوء',
                    'planned_minutes': 5,
                    'duration_minutes': 5,
                    'remaining_seconds': 300,
                    'status': 'active',
                    'started_at': DateTime.now().toUtc().toIso8601String(),
                    'target_ends_at': DateTime.now()
                        .toUtc()
                        .add(const Duration(minutes: 5))
                        .toIso8601String(),
                    'accumulated_paused_seconds': 0,
                    'source_type': 'chat',
                  },
                }),
              ),
              200,
            );
          }
          if (path.endsWith('/focus-sessions/active')) {
            return http.Response('{"session": null}', 200);
          }
          return http.Response('{}', 200);
        }),
      );

      final user = UserProfile.fromJson({
        'id': 'u-ux',
        'display_name': 'سارة',
        'locale': 'ar_eg',
        'baseline_role': 'warm_companion',
        'radar_opt_in': false,
        'incognito_default': false,
        'location_consent': false,
        'created_at': '2026-12-15T10:00:00Z',
      });

      final focusCtrl = FocusSessionController(apiClient: api, userId: 'u-ux');

      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: ChatScreen(
                apiClient: api,
                user: user,
                focusController: focusCtrl,
                notificationsEnabled: false,
                onRemindersOrMemoriesUpdated: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Empty chat centers composer + greeting with seasonal cap & toggleable suggestions
      final composerFieldFinder =
          find.widgetWithText(TextField, 'اكتب رسالتك أو طلب التذكير...');
      expect(composerFieldFinder, findsOneWidget);
      expect(find.byType(SeasonalEdgeCap), findsOneWidget);
      final emptyComposerTopY = tester.getTopLeft(composerFieldFinder).dy;
      expect(emptyComposerTopY, lessThan(600));
      expect(find.text('ساعدني أبدأ ⚡'), findsOneWidget);
      await tester.tap(find.text('إخفاء الاقتراحات'));
      await tester.pumpAndSettle();
      expect(find.text('ساعدني أبدأ ⚡'), findsNothing);
      expect(find.text('عرض الاقتراحات'), findsOneWidget);
      await tester.tap(find.text('عرض الاقتراحات'));
      await tester.pumpAndSettle();
      expect(find.text('ساعدني أبدأ ⚡'), findsOneWidget);

      // Verify Customizer has no manual persona pickers and instead explains auto-adaptation
      await tester.tap(find.text('تخصيص المساعد'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('أسلوب الرد: يتكيّف تلقائيًا مع كلامك ونبرتك'),
        findsOneWidget,
      );
      expect(find.text('العصبي 🔥'), findsNothing);
      expect(find.text('دافئة ورعاية ❤️'), findsNothing);
      await tester.tap(find.byIcon(Icons.close_rounded).last);
      await tester.pumpAndSettle();

      // 2. Sending shows «جارٍ الإرسال…» immediately and docks composer cleanly at bottom!
      await tester.enterText(
        composerFieldFinder,
        'ساعدني أبدأ مراجعة الفيزياء، عايز جلسة تركيز',
      );
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      expect(find.text('جارٍ الإرسال…'), findsOneWidget);
      final dockedComposerTopY = tester.getTopLeft(composerFieldFinder).dy;
      expect(dockedComposerTopY, greaterThan(emptyComposerTopY));

      // Also verify SeasonToggleButton toggles seasonal caps off and switches season cleanly
      SeasonalController.instance.setEnabled(true);
      await tester.pump();
      expect(find.byType(SeasonalEdgeCap), findsOneWidget);
      SeasonalController.instance.setEnabled(false);
      await tester.pump();
      expect(find.byType(CustomPaint, skipOffstage: false), findsWidgets);
      SeasonalController.instance.setEnabled(true);
      SeasonalController.instance.setSeasonOverride(VirtualMumSeason.winter);
      await tester.pump();

      chatCompleter.complete(
        http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'reply': 'نبدأ بخطوة واضحة لـ مراجعة الفيزياء لمدة 5 دقايق.',
              'is_incognito': false,
              'detected_intent': 'focus_start',
              'structured_actions': [
                {
                  'type': 'focus_start',
                  'task': 'مراجعة الفيزياء',
                  'duration': 5,
                  'label': 'ابدأ جلسة تركيز (5 د)',
                  'status': 'ready',
                },
              ],
              'created_reminders': [],
              'saved_memories': [],
              'persona_traits': {},
              'retrieved_memory_count': 0,
            }),
          ),
          200,
        ),
      );
      await tester.pumpAndSettle();

      final msgScrollable = find.byWidgetPredicate(
        (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
      );
      await tester.scrollUntilVisible(
        find.text('تم الإرسال'),
        -180,
        scrollable: msgScrollable.first,
      );
      expect(find.text('تم الإرسال'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('ابدأ جلسة تركيز (5 د)'),
        180,
        scrollable: msgScrollable.first,
      );
      await tester.ensureVisible(find.text('ابدأ جلسة تركيز (5 د)'));
      await tester.pumpAndSettle();
      expect(find.text('إجراء: جلسة تركيز'), findsOneWidget);
      expect(find.text('الحالة: جاهز للبدء'), findsOneWidget);
      expect(find.textContaining('إشعارات المتصفح غير مفعّلة'), findsOneWidget);
      expect(focusStartCalls, 0);

      // 3. 1-tap start from the structured card launches live focus session sheet cleanly
      await tester.tap(find.text('ابدأ جلسة تركيز (5 د)'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(focusStartCalls, 1);
      expect(find.text('إيقاف مؤقت'), findsOneWidget);

      // Minimize focus sheet cleanly
      await tester.tap(find.byTooltip('تصغير'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      // 4. Failed send shows «فشل الإرسال», preserves draft in «تعديل في المربع», and retries cleanly
      failNextChat = true;
      await tester.enterText(
        find.widgetWithText(TextField, 'اكتب رسالتك أو طلب التذكير...'),
        'رسالة هتفشل أول مرة',
      );
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 300));

      await tester.scrollUntilVisible(
        find.text('فشل الإرسال'),
        160,
        scrollable: msgScrollable.first,
      );
      expect(find.text('فشل الإرسال'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('إعادة المحاولة'),
        160,
        scrollable: msgScrollable.first,
      );
      expect(find.text('إعادة المحاولة'), findsOneWidget);
      expect(find.text('تعديل في المربع'), findsOneWidget);

      failNextChat = false;
      await tester.ensureVisible(find.text('تعديل في المربع'));
      await tester.tap(find.text('تعديل في المربع'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      final composerField = tester.widget<TextField>(
        find.widgetWithText(TextField, 'اكتب رسالتك أو طلب التذكير...'),
      );
      expect(composerField.controller?.text, 'رسالة هتفشل أول مرة');

      await tester.ensureVisible(find.text('إعادة المحاولة'));
      await tester.tap(find.text('إعادة المحاولة'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('إعادة المحاولة'), findsNothing);
      await tester.scrollUntilVisible(
        find.text('تم الإرسال'),
        -180,
        scrollable: msgScrollable.first,
      );
      expect(find.text('تم الإرسال'), findsWidgets);
      expect(find.text('فشل الإرسال'), findsNothing);
      focusCtrl.dispose();
    },
  );

  testWidgets(
    'Acceptance: Focus card keeps clean taskTitle, preserves 5m over 10m available, supports 5/10/25/custom, fails honestly, and has zero duplicate Semantics buttons',
    (WidgetTester tester) async {
      final semHandle = tester.ensureSemantics();

      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final capturedFocusPayloads = <Map<String, dynamic>>[];
      var failFocusStart = false;

      final api = VirtualMumApiClient(
        baseUrl: 'http://localhost:8000',
        client: MockClient((req) async {
          final path = req.url.path;
          if (path.endsWith('/messages')) {
            return http.Response('{"messages": []}', 200);
          }
          if (path.endsWith('/focus-sessions/active')) {
            return http.Response('{"session": null}', 200);
          }
          if (path.endsWith('/chat/stream')) {
            return http.Response('{"detail": "use /chat fallback"}', 501);
          }
          if (path.endsWith('/chat')) {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'reply': 'ممتاز إنك قررت تبدأ! جهّزت لك خطوة صغيرة ومؤقت تحت.',
                  'is_incognito': false,
                  'detected_intent': 'focus_start',
                  'structured_actions': [
                    {
                      'type': 'focus_start',
                      'task': 'مراجعة فصل في الفيزياء',
                      'task_title': 'مراجعة فصل في الفيزياء',
                      'full_task_context':
                          'ساعدني أبدأ مراجعة فصل في الفيزياء، عندي 10 دقايق ومش عارف أبدأ. عايز خطوة صغيرة وجلسة تركيز',
                      'step_text': 'افتح الفصل واقرأ العناوين الرئيسية بس.',
                      'duration': 5,
                      'suggested_minutes': 5,
                      'selected_minutes': 5,
                      'available_minutes': 10,
                      'label': 'ابدأ جلسة تركيز (5 د)',
                      'status': 'ready',
                    },
                  ],
                  'created_reminders': [],
                  'saved_memories': [],
                  'persona_traits': {},
                  'retrieved_memory_count': 0,
                }),
              ),
              200,
            );
          }
          if (path.endsWith('/focus-sessions') && req.method == 'POST') {
            if (failFocusStart) {
              return http.Response('{"detail": "DB unavailable"}', 500);
            }
            final body = jsonDecode(req.body) as Map<String, dynamic>;
            capturedFocusPayloads.add(body);
            final mins = (body['duration_minutes'] as int?) ?? 5;
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'session': {
                    'id': 'foc-acc-${capturedFocusPayloads.length}',
                    'user_id': 'u-acc',
                    'task_title': body['task_title'],
                    'step_text': body['step_text'],
                    'duration_minutes': mins,
                    'remaining_seconds': mins * 60,
                    'status': 'active',
                    'started_at': DateTime.now().toUtc().toIso8601String(),
                    'target_ends_at': DateTime.now()
                        .toUtc()
                        .add(Duration(minutes: mins))
                        .toIso8601String(),
                    'paused_total_seconds': 0,
                    'source_type': 'chat',
                  },
                }),
              ),
              200,
            );
          }
          return http.Response('{}', 200);
        }),
      );

      final user = UserProfile.fromJson({
        'id': 'u-acc',
        'display_name': 'عمر',
        'locale': 'ar_eg',
        'baseline_role': 'warm_companion',
        'user_gender': 'male',
        'radar_opt_in': false,
        'incognito_default': false,
        'location_consent': false,
        'created_at': '2026-12-22T10:00:00Z',
      });

      final focusCtrl = FocusSessionController(apiClient: api, userId: 'u-acc');

      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: ChatScreen(
                apiClient: api,
                user: user,
                focusController: focusCtrl,
                notificationsEnabled: false,
                onRemindersOrMemoriesUpdated: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      List<String> collectButtonLabels() {
        SemanticsNode root = tester.getSemantics(find.byType(ChatScreen));
        while (root.parent != null) {
          root = root.parent!;
        }
        final labels = <String>[];
        String findSubtreeTooltip(SemanticsNode n) {
          final d = n.getSemanticsData();
          if (d.tooltip.isNotEmpty) return d.tooltip;
          var found = '';
          n.visitChildren((c) {
            if (found.isEmpty) found = findSubtreeTooltip(c);
            return found.isEmpty;
          });
          return found;
        }
        void visit(SemanticsNode node, String inheritedTooltip) {
          final data = node.getSemanticsData();
          final effTooltip =
              data.tooltip.isNotEmpty ? data.tooltip : inheritedTooltip;
          if (data.flagsCollection.isButton) {
            final t = effTooltip.isNotEmpty
                ? effTooltip
                : findSubtreeTooltip(node);
            final name = (data.label.isNotEmpty ? data.label : t).trim();
            labels.add(name);
          }
          node.visitChildren((child) {
            visit(child, effTooltip);
            return true;
          });
        }
        visit(root, '');
        return labels;
      }

      List<String> collectAllSemanticsLabels() {
        SemanticsNode root = tester.getSemantics(find.byType(ChatScreen));
        while (root.parent != null) {
          root = root.parent!;
        }
        final labels = <String>[];
        void visit(SemanticsNode node) {
          final l = node.getSemanticsData().label.trim();
          if (l.isNotEmpty) labels.add(l);
          node.visitChildren((child) {
            visit(child);
            return true;
          });
        }
        visit(root);
        return labels;
      }

      // 1. Pre-send Semantics check: ZERO duplicate button nodes & ZERO emoji in quick-chip names
      final preButtons = collectButtonLabels();
      expect(
        preButtons.where((l) => l.contains('تخصيص المساعد')).length,
        1,
        reason: 'preButtons=$preButtons',
      );
      expect(
        preButtons.where((l) => l.contains('إخفاء الاقتراحات')).length,
        1,
        reason: 'preButtons=$preButtons',
      );
      expect(
        preButtons.where((l) => l == 'ساعدني أبدأ').length,
        1,
        reason: 'preButtons=$preButtons',
      );
      expect(
        preButtons.where((l) => l == 'شجعني على طريقتك').length,
        1,
        reason: 'preButtons=$preButtons',
      );
      expect(preButtons.any((l) => l.contains('⚡') || l.contains('😂')), isFalse);
      expect(
        preButtons.where((l) => l == 'رفع صورة').length,
        1,
        reason: 'preButtons=$preButtons',
      );
      expect(
        preButtons.where((l) => l == 'تسجيل صوت').length,
        1,
        reason: 'preButtons=$preButtons',
      );
      expect(
        preButtons.where((l) => l == 'إرسال').length,
        1,
        reason: 'preButtons=$preButtons',
      );

      // 2. Send Physics request mentioning 10m available: keeps 5m default, clean taskTitle, no step duplication
      await tester.enterText(
        find.widgetWithText(TextField, 'اكتب رسالتك أو طلب التذكير...'),
        'ساعدني أبدأ مراجعة فصل في الفيزياء، عندي 10 دقايق ومش عارف أبدأ. عايز خطوة صغيرة وجلسة تركيز',
      );
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pumpAndSettle();

      expect(find.text('المهمة: مراجعة فصل في الفيزياء'), findsOneWidget);
      expect(find.text('الخطوة: افتح الفصل واقرأ العناوين الرئيسية بس.'), findsOneWidget);
      expect(find.text('عندك 10 د متاحة، والخطوة المقترحة 5 د'), findsOneWidget);
      expect(find.text('ابدأ جلسة تركيز (5 د)'), findsOneWidget);

      // 3. Post-send Semantics check: ZERO outer bubble button wrapping & each card action appears ONCE
      final postButtons = collectButtonLabels();
      expect(
        postButtons.where((l) => l.contains('ممتاز إنك قررت تبدأ')).length,
        0,
      );
      expect(
        postButtons.where((l) => l == 'ابدأ جلسة تركيز (5 د)').length,
        1,
      );
      expect(
        postButtons.where((l) => l == 'صغّر الخطوة').length,
        1,
      );
      expect(
        postButtons.where((l) => l == 'غيّر المهمة').length,
        1,
      );

      // Delivery status badge must expose ONE Semantics node ("حالة الرسالة: تم الإرسال")
      // and never duplicate "تم الإرسال" via an un-excluded child Text node.
      await tester.ensureVisible(find.text('تم الإرسال'));
      await tester.pumpAndSettle();
      final statusLabels = collectAllSemanticsLabels()
          .where((l) => l.contains('تم الإرسال') || l.contains('حالة الرسالة'))
          .toList();
      expect(
        statusLabels,
        equals(const ['حالة الرسالة: تم الإرسال']),
        reason: 'Expected single status node without duplication, got $statusLabels',
      );
      await tester.ensureVisible(find.text('10 د'));
      await tester.pumpAndSettle();

      // 4. Switch durations 5 -> 10 -> 25 -> custom 18 and verify Semantics + start label update cleanly
      await tester.tap(find.text('10 د'));
      await tester.pumpAndSettle();
      expect(find.text('ابدأ جلسة تركيز (10 د)'), findsOneWidget);
      expect(
        find.text('المدة المختارة الآن 10 د (المقترحة كانت 5 د)'),
        findsOneWidget,
      );
      expect(
        collectButtonLabels().where((l) => l == 'ابدأ جلسة تركيز (10 د)').length,
        1,
      );

      await tester.tap(find.text('25 د'));
      await tester.pumpAndSettle();
      expect(find.text('ابدأ جلسة تركيز (25 د)'), findsOneWidget);

      await tester.tap(find.text('مخصصة'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'عدد الدقائق (من 2 إلى 90)'),
        '18',
      );
      await tester.tap(find.text('تطبيق'));
      await tester.pumpAndSettle();
      expect(find.text('ابدأ جلسة تركيز (18 د)'), findsOneWidget);

      // 5. Failed focus start shows honest status without opening timer sheet, then retry succeeds
      failFocusStart = true;
      await tester.tap(find.text('ابدأ جلسة تركيز (18 د)'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('الحالة: تعذر البدء'), findsOneWidget);
      expect(find.text('إيقاف مؤقت'), findsNothing);
      expect(capturedFocusPayloads, isEmpty);

      failFocusStart = false;
      await tester.tap(find.text('ابدأ جلسة تركيز (18 د)'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(capturedFocusPayloads.length, 1);
      expect(capturedFocusPayloads.first['task_title'], 'مراجعة فصل في الفيزياء');
      expect(capturedFocusPayloads.first['duration_minutes'], 18);
      expect(find.text('مراجعة فصل في الفيزياء'), findsWidgets);
      expect(find.text('إيقاف مؤقت'), findsOneWidget);
      focusCtrl.dispose();
      semHandle.dispose();
    },
  );

  testWidgets(
    'Instant voice playback starts immediately without waiting on slow neural TTS',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var ttsCallCount = 0;
      final spokenTexts = <String>[];
      final api = VirtualMumApiClient(
        baseUrl: 'http://localhost:8000',
        client: MockClient((req) async {
          final path = req.url.path;
          if (path.endsWith('/chat-threads')) {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'threads': [
                    {
                      'id': 'thr-v1',
                      'user_id': 'u-voice',
                      'title': 'مذاكرة الفيزياء',
                      'message_count': 2,
                      'last_message_preview': 'ابدأ بخطوة صغيرة.',
                      'updated_at': DateTime.now().toUtc().toIso8601String(),
                    },
                  ],
                }),
              ),
              200,
            );
          }
          if (path.endsWith('/messages')) {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'messages': [
                    {
                      'id': 'm-ai-1',
                      'role': 'assistant',
                      'content': 'ابدأ دلوقتي بحل مسألة واحدة سهلة.',
                      'is_incognito': false,
                      'created_at': DateTime.now().toUtc().toIso8601String(),
                    },
                  ],
                }),
              ),
              200,
            );
          }
          if (path.endsWith('/tts')) {
            ttsCallCount++;
            await Future<void>.delayed(const Duration(seconds: 3));
            return http.Response('{"audio_base64":"","mime_type":"audio/wav"}', 200);
          }
          if (path.endsWith('/focus-sessions/active')) {
            return http.Response('{"session": null}', 200);
          }
          return http.Response('{}', 200);
        }),
      );

      final user = UserProfile.fromJson({
        'id': 'u-voice',
        'display_name': 'كريم',
        'locale': 'ar_eg',
        'baseline_role': 'warm_companion',
        'user_gender': 'male',
        'voice_gender': 'female',
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: ChatScreen(
                apiClient: api,
                user: user,
                onRemindersOrMemoriesUpdated: () {},
                speakTextOverride: (
                  text, {
                  preferredLang,
                  voiceGender = 'female',
                  onEnded,
                }) {
                  spokenTexts.add(text);
                  return 'OK';
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('استمع للرد (بنت)'), findsOneWidget);
      await tester.tap(find.text('استمع للرد (بنت)'));
      // Only a single frame pump: audio must begin immediately with ZERO waiting spinner!
      await tester.pump();

      expect(spokenTexts.length, 1);
      expect(spokenTexts.first, contains('ابدأ دلوقتي'));
      expect(ttsCallCount, 0);
      expect(find.text('جاري تحضير الصوت...'), findsNothing);
      expect(find.text('إيقاف الصوت'), findsOneWidget);

      await tester.tap(find.text('إيقاف الصوت'));
      await tester.pump();
      expect(find.text('استمع للرد (بنت)'), findsOneWidget);
    },
  );

  testWidgets(
    'Multi-chat topics sidebar creates, isolates, auto-titles, renames, deletes threads and fits 390x844 mobile cleanly',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final threadsStore = <Map<String, dynamic>>[
        {
          'id': 'thr-phy',
          'user_id': 'u-threads',
          'title': 'مذاكرة الفيزياء',
          'message_count': 2,
          'last_message_preview': 'مراجعة الفصل التاني',
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        },
        {
          'id': 'thr-gym',
          'user_id': 'u-threads',
          'title': 'خطة التمرين والأكل',
          'message_count': 2,
          'last_message_preview': 'تمرين صدر وكتف النهارده',
          'updated_at': DateTime.now()
              .toUtc()
              .subtract(const Duration(hours: 3))
              .toIso8601String(),
        },
      ];
      final messagesByThread = <String, List<Map<String, dynamic>>>{
        'thr-phy': [
          {
            'id': 'mp1',
            'role': 'user',
            'content': 'عايز أراجع قانون أوم',
            'is_incognito': false,
            'created_at': DateTime.now().toUtc().toIso8601String(),
          },
          {
            'id': 'mp2',
            'role': 'assistant',
            'content': 'رسالة الفيزياء المعزولة.',
            'is_incognito': false,
            'created_at': DateTime.now().toUtc().toIso8601String(),
          },
        ],
        'thr-gym': [
          {
            'id': 'mg1',
            'role': 'user',
            'content': 'تمرين النهارده إيه؟',
            'is_incognito': false,
            'created_at': DateTime.now().toUtc().toIso8601String(),
          },
          {
            'id': 'mg2',
            'role': 'assistant',
            'content': 'رسالة التمرين المعزولة.',
            'is_incognito': false,
            'created_at': DateTime.now().toUtc().toIso8601String(),
          },
        ],
      };

      var nextSeq = 1;
      String? lastChatThreadId;

      final api = VirtualMumApiClient(
        baseUrl: 'http://localhost:8000',
        client: MockClient((req) async {
          final path = req.url.path;
          final method = req.method;
          if (path.endsWith('/chat-threads') && method == 'GET') {
            return http.Response.bytes(
              utf8.encode(jsonEncode({'threads': threadsStore})),
              200,
            );
          }
          if (path.endsWith('/chat/threads') && method == 'POST') {
            final newId = 'thr-new-${nextSeq++}';
            final thread = {
              'id': newId,
              'user_id': 'u-threads',
              'title': 'محادثة جديدة',
              'message_count': 0,
              'last_message_preview': '',
              'updated_at': DateTime.now().toUtc().toIso8601String(),
            };
            threadsStore.insert(0, thread);
            messagesByThread[newId] = [];
            return http.Response.bytes(
              utf8.encode(jsonEncode({'thread': thread})),
              200,
            );
          }
          if (path.contains('/chat/threads/') && method == 'PATCH') {
            final tid = path.split('/').last;
            final body = jsonDecode(req.body) as Map<String, dynamic>;
            final idx = threadsStore.indexWhere((t) => t['id'] == tid);
            if (idx >= 0) {
              threadsStore[idx]['title'] = body['title'];
              return http.Response.bytes(
                utf8.encode(jsonEncode({'thread': threadsStore[idx]})),
                200,
              );
            }
          }
          if (path.contains('/chat/threads/') && method == 'DELETE') {
            final tid = path.split('/').last;
            threadsStore.removeWhere((t) => t['id'] == tid);
            messagesByThread.remove(tid);
            return http.Response('{"ok": true}', 200);
          }
          if (path.endsWith('/messages') && method == 'GET') {
            final tid = req.url.queryParameters['thread_id'] ?? 'thr-phy';
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({'messages': messagesByThread[tid] ?? const []}),
              ),
              200,
            );
          }
          if (path.endsWith('/chat/stream')) {
            return http.Response('{"detail": "fallback"}', 501);
          }
          if (path.endsWith('/chat') && method == 'POST') {
            final body = jsonDecode(req.body) as Map<String, dynamic>;
            final tid = (body['thread_id'] as String?) ?? 'thr-phy';
            lastChatThreadId = tid;
            const autoTitle = 'خطة حفظ القرآن';
            final idx = threadsStore.indexWhere((t) => t['id'] == tid);
            if (idx >= 0) {
              threadsStore[idx]['title'] = autoTitle;
            }
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'reply': 'ممتاز! نبدأ بنص صفحة النهارده.',
                  'is_incognito': false,
                  'thread_id': tid,
                  'thread_title': autoTitle,
                  'created_reminders': [],
                  'saved_memories': [],
                  'persona_traits': {},
                  'retrieved_memory_count': 0,
                }),
              ),
              200,
            );
          }
          if (path.endsWith('/focus-sessions/active')) {
            return http.Response('{"session": null}', 200);
          }
          return http.Response('{}', 200);
        }),
      );

      final user = UserProfile.fromJson({
        'id': 'u-threads',
        'display_name': 'سيف',
        'locale': 'ar_eg',
        'baseline_role': 'warm_companion',
        'user_gender': 'male',
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: ChatScreen(
                apiClient: api,
                user: user,
                onRemindersOrMemoriesUpdated: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Desktop sidebar renders both topics + shows isolated Physics messages.
      expect(find.text('محادثة جديدة'), findsOneWidget);
      expect(find.text('مذاكرة الفيزياء'), findsOneWidget);
      expect(find.text('خطة التمرين والأكل'), findsOneWidget);
      expect(
        find.text('رسالة الفيزياء المعزولة.', findRichText: true),
        findsOneWidget,
      );
      expect(
        find.text('رسالة التمرين المعزولة.', findRichText: true),
        findsNothing,
      );

      // Switch to Gym thread -> isolated messages swap cleanly.
      await tester.tap(find.text('خطة التمرين والأكل'));
      await tester.pumpAndSettle();
      expect(
        find.text('رسالة التمرين المعزولة.', findRichText: true),
        findsOneWidget,
      );
      expect(
        find.text('رسالة الفيزياء المعزولة.', findRichText: true),
        findsNothing,
      );

      // Create new topic chat and send a message -> thread gets auto-titled in sidebar.
      await tester.tap(find.text('محادثة جديدة'));
      await tester.pumpAndSettle();
      expect(
        find.text('رسالة التمرين المعزولة.', findRichText: true),
        findsNothing,
      );

      await tester.enterText(
        find.widgetWithText(TextField, 'اكتب رسالتك أو طلب التذكير...'),
        'عايز خطة حفظ القرآن',
      );
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pumpAndSettle();
      expect(lastChatThreadId, 'thr-new-1');
      expect(find.text('خطة حفظ القرآن'), findsOneWidget);
      expect(
        find.text('ممتاز! نبدأ بنص صفحة النهارده.', findRichText: true),
        findsOneWidget,
      );

      // Rename first thread via overflow menu and confirm updated title renders.
      await tester.tap(find.byTooltip('خيارات المحادثة').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('تعديل الاسم'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'عنوان الموضوع'),
        'حفظ الجزء الثلاثين',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'حفظ'));
      await tester.pumpAndSettle();
      expect(find.text('حفظ الجزء الثلاثين'), findsOneWidget);

      // Delete the renamed thread via overflow menu and confirm fallback to next thread.
      await tester.tap(find.byTooltip('خيارات المحادثة').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('حذف'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'حذف'));
      await tester.pumpAndSettle();
      expect(find.text('حفظ الجزء الثلاثين'), findsNothing);
      expect(find.text('مذاكرة الفيزياء'), findsOneWidget);

      // Resize to narrow Mobile 390x844 -> header compact bar fits with zero overflow.
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('جديدة'), findsOneWidget);

      // Open Mobile bottom sheet topic switcher.
      await tester.tap(find.byIcon(Icons.keyboard_arrow_down_rounded));
      await tester.pumpAndSettle();
      expect(find.text('المواضيع والمحادثات'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Feature 1 Acceptance: Resume Where You Left Off restores timestamp time, saves checkpoint only on consent, restarts without duplicate, dismisses without deleting task, and marks expired away session cleanly',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final nowUtc = DateTime.now().toUtc();
      Map<String, dynamic>? activeSession = {
        'id': 'foc-res-1',
        'user_id': 'u-res',
        'task_title': 'مراجعة الفصل الرابع كيمياء',
        'source_type': 'daily_plan',
        'source_id': 'dp-task-1',
        'step_text': 'حل أول 3 مسائل',
        'duration_minutes': 10,
        'status': 'paused',
        'started_at': nowUtc.subtract(const Duration(minutes: 6)).toIso8601String(),
        'target_ends_at': nowUtc.add(const Duration(minutes: 4)).toIso8601String(),
        'paused_at': nowUtc.toIso8601String(),
        'paused_total_seconds': 0,
        'where_left_off': null,
        'resume_dismissed': false,
        'linked_task_done': false,
        'remaining_seconds': 240,
        'expired_while_away': false,
        'updated_at': nowUtc.toIso8601String(),
      };
      final patchedActions = <Map<String, dynamic>>[];

      final api = VirtualMumApiClient(
        baseUrl: 'http://localhost:8000',
        client: MockClient((req) async {
          final path = req.url.path;
          if (path.endsWith('/focus-sessions/active')) {
            return http.Response.bytes(
              utf8.encode(jsonEncode({'session': activeSession})),
              200,
            );
          }
          if (path.contains('/focus-sessions/') && req.method == 'PATCH') {
            final body = jsonDecode(req.body) as Map<String, dynamic>;
            patchedActions.add(body);
            final action = body['action'];
            if (action == 'save_checkpoint') {
              activeSession = {
                ...activeSession!,
                'where_left_off': body['where_left_off'],
              };
            } else if (action == 'dismiss_resume') {
              activeSession = {
                ...activeSession!,
                'resume_dismissed': true,
              };
            } else if (action == 'restart') {
              activeSession = {
                ...activeSession!,
                'id': 'foc-res-2',
                'status': 'active',
                'paused_at': null,
                'resume_dismissed': false,
                'duration_minutes': body['duration_minutes'] ?? 10,
                'target_ends_at': DateTime.now()
                    .toUtc()
                    .add(const Duration(minutes: 10))
                    .toIso8601String(),
                'remaining_seconds': 600,
              };
            } else if (action == 'resume') {
              activeSession = {
                ...activeSession!,
                'status': 'active',
                'paused_at': null,
                'resume_dismissed': false,
              };
            } else if (action == 'finish') {
              final doneSession = {
                ...activeSession!,
                'status': 'completed',
                'outcome': body['outcome'] ?? 'done',
                'ended_at': DateTime.now().toUtc().toIso8601String(),
              };
              activeSession = null;
              return http.Response.bytes(
                utf8.encode(jsonEncode({'session': doneSession})),
                200,
              );
            }
            return http.Response.bytes(
              utf8.encode(jsonEncode({'session': activeSession})),
              200,
            );
          }
          if (path.endsWith('/messages')) {
            return http.Response('{"messages": []}', 200);
          }
          return http.Response('{}', 200);
        }),
      );

      final user = UserProfile.fromJson({
        'id': 'u-res',
        'display_name': 'ندى',
        'locale': 'ar_eg',
        'baseline_role': 'warm_companion',
        'user_gender': 'female',
      });

      final focusCtrl = FocusSessionController(apiClient: api, userId: 'u-res');
      await focusCtrl.restore();

      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: ChatScreen(
                apiClient: api,
                user: user,
                focusController: focusCtrl,
                onRemindersOrMemoriesUpdated: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Shows compact «كمّل من مكانك» card with task title, next step, exact paused time 04:00 (NOT auto-running)
      expect(find.text('كمّل من مكانك'), findsOneWidget);
      expect(find.text('مراجعة الفصل الرابع كيمياء'), findsOneWidget);
      expect(find.text('الخطوة التالية: حل أول 3 مسائل'), findsOneWidget);
      expect(find.text('04:00'), findsOneWidget);
      expect(find.text('متوقفة'), findsOneWidget);
      expect(find.text('كمّل الجلسة'), findsOneWidget);
      expect(find.text('حفظ النقطة'), findsNothing); // Collapsed by default for compactness!
      final compactSize = tester.getSize(find.byType(ResumeFocusCard));
      expect(compactSize.height, lessThan(155));
      expect(patchedActions, isEmpty); // Did NOT auto-resume!

      // 2. Expanding «فين وقفت؟», typing without saving does not call backend; explicit "حفظ النقطة" stores note & collapses
      await tester.tap(find.text('فين وقفت؟'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'اكتب آخر نقطة وصلت لها لو حابب...'),
        'وصلت عند سؤال الاتزان',
      );
      expect(patchedActions, isEmpty);
      await tester.tap(find.text('حفظ النقطة'));
      await tester.pumpAndSettle();
      expect(
        patchedActions.where((a) => a['action'] == 'save_checkpoint').length,
        1,
      );
      expect(find.text('فين وقفت: وصلت عند سؤال الاتزان'), findsOneWidget);
      expect(find.text('حفظ النقطة'), findsNothing);

      // 3. "المزيد" -> "إغلاق" dismisses card cleanly without deleting task
      await tester.tap(find.text('المزيد'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('إغلاق'));
      await tester.pumpAndSettle();
      expect(patchedActions.last['action'], 'dismiss_resume');
      expect(find.text('كمّل من مكانك'), findsNothing);

      // 4. Reload with active-but-not-dismissed session -> shows card & "المزيد" -> "ابدأ من جديد" calls restart
      activeSession = {
        ...activeSession!,
        'resume_dismissed': false,
      };
      final focusCtrl2 = FocusSessionController(apiClient: api, userId: 'u-res');
      await focusCtrl2.restore();
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: ChatScreen(
                apiClient: api,
                user: user,
                focusController: focusCtrl2,
                onRemindersOrMemoriesUpdated: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('المزيد'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('ابدأ من جديد'));
      await tester.pumpAndSettle();
      expect(patchedActions.last['action'], 'restart');
      expect(find.text('إيقاف مؤقت'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close_rounded).last);
      await tester.pumpAndSettle();

      // 5. Expired session while away shows finished state & asks "هل خلصت المهمة؟"
      activeSession = {
        ...activeSession!,
        'status': 'active',
        'target_ends_at': DateTime.now()
            .toUtc()
            .subtract(const Duration(minutes: 2))
            .toIso8601String(),
        'remaining_seconds': 0,
        'expired_while_away': true,
      };
      var linkedTaskAutoCompleted = false;
      final focusCtrl3 = FocusSessionController(
        apiClient: api,
        userId: 'u-res',
        onConfirmLinkedTaskDone: (_, _) async {
          linkedTaskAutoCompleted = true;
        },
      );
      await focusCtrl3.restore();
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: ChatScreen(
                apiClient: api,
                user: user,
                focusController: focusCtrl3,
                onRemindersOrMemoriesUpdated: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('منتهية'), findsOneWidget);
      expect(
        find.text('انتهى وقت الجلسة أثناء غيابك — هل خلصت المهمة؟'),
        findsOneWidget,
      );
      expect(find.text('أيوه، خلصت ✅'), findsOneWidget);

      // 6. Responsive 390x844 fits with zero overflow before finishing
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 7. Tapping "أيوه، خلصت ✅" on expired session MUST ask before marking linked task done
      await tester.tap(find.text('أيوه، خلصت ✅'));
      await tester.pumpAndSettle();
      expect(find.text('تسجيل إنجاز المهمة'), findsOneWidget);
      await tester.tap(find.text('لا، خليها مفتوحة'));
      await tester.pumpAndSettle();
      expect(linkedTaskAutoCompleted, isFalse);

      focusCtrl.dispose();
      focusCtrl2.dispose();
      focusCtrl3.dispose();
    },
  );

  testWidgets(
    'Fix 2 Modal Sizing: Task Breakdown dialog hugs content on 1280x900 desktop, scrolls cleanly with 6 steps, and keeps footer visible on 390x844 mobile',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final api = VirtualMumApiClient(
        baseUrl: 'http://localhost:8000',
        client: MockClient((req) async {
          if (req.url.path.endsWith('/tasks/breakdown')) {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'steps': [
                    {'id': 's1', 'title': 'افتح الكتاب على الفصل الأول', 'is_done': false, 'order': 0},
                    {'id': 's2', 'title': 'لخّص أهم التعريفات', 'is_done': false, 'order': 1},
                    {'id': 's3', 'title': 'حل سؤال واحد للتأكد', 'is_done': false, 'order': 2},
                  ],
                }),
              ),
              200,
            );
          }
          return http.Response('{}', 200);
        }),
      );

      Widget harness() => MaterialApp(
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: Scaffold(
                body: Center(
                  child: Builder(
                    builder: (ctx) => ElevatedButton(
                      onPressed: () => showTaskBreakdownEditor(
                        context: ctx,
                        apiClient: api,
                        userId: 'u-brk-size',
                        taskTitle: 'مراجعة الفيزياء',
                        onApprove: (_) async {},
                      ),
                      child: const Text('فتح التقسيم'),
                    ),
                  ),
                ),
              ),
            ),
          );

      // 1. Desktop 1280x900: Dialog hugs content (NOT fullscreen ~900px) & footer buttons visible
      await tester.pumpWidget(harness());
      await tester.tap(find.text('فتح التقسيم'));
      await tester.pumpAndSettle();

      expect(find.byType(Dialog), findsOneWidget);
      final dialogCard = find
          .descendant(
            of: find.byType(Dialog),
            matching: find.byType(Material),
          )
          .first;
      final deskSize = tester.getSize(dialogCard);
      expect(deskSize.height, lessThan(560));
      expect(find.text('إلغاء'), findsOneWidget);
      expect(find.text('اعتماد الخطوات'), findsOneWidget);

      // 2. Adding extra steps increases list inside bounded scrollable region without breaking footer
      for (var i = 0; i < 4; i++) {
        await tester.tap(find.text('إضافة خطوة'));
        await tester.pumpAndSettle();
      }
      final deskTallSize = tester.getSize(dialogCard);
      expect(deskTallSize.height, greaterThan(deskSize.height));
      expect(deskTallSize.height, lessThanOrEqualTo(620));
      expect(find.text('اعتماد الخطوات'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('إلغاء'));
      await tester.pumpAndSettle();

      // 3. Mobile 390x844: BottomSheet fits within screen bounds with visible pinned footer
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpWidget(harness());
      await tester.tap(find.text('فتح التقسيم'));
      await tester.pumpAndSettle();

      expect(find.byType(BottomSheet), findsOneWidget);
      final mobSize = tester.getSize(find.byType(BottomSheet));
      expect(mobSize.height, lessThan(760));
      expect(find.text('إلغاء'), findsOneWidget);
      expect(find.text('اعتماد الخطوات'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Fix 1 Closure Accounting: DailyClosureCard excludes active/paused sessions from completed count, warns before moving open-session task, and updates once confirmed',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final today = DateTime.now();
      final todayStr =
          '${today.year}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}';
      final tomorrowDt = today.add(const Duration(days: 1));
      final tomorrowStr =
          '${tomorrowDt.year}-${tomorrowDt.month.toString().padLeft(2, '0')}-${tomorrowDt.day.toString().padLeft(2, '0')}';

      final nowUtc = DateTime.now().toUtc();
      Map<String, dynamic>? liveSession = {
        'id': 'foc-closure-1',
        'user_id': 'u-clos',
        'task_title': 'مذاكرة: حل مسائل فيزياء',
        'source_type': 'daily_plan',
        'source_id': 'dp-phys-1',
        'step_text': 'حل مسألة واحدة',
        'duration_minutes': 5,
        'status': 'active',
        'started_at': nowUtc.subtract(const Duration(seconds: 13)).toIso8601String(),
        'target_ends_at': nowUtc.add(const Duration(seconds: 287)).toIso8601String(),
        'paused_at': null,
        'paused_total_seconds': 0,
        'where_left_off': null,
        'resume_dismissed': false,
        'linked_task_done': false,
        'remaining_seconds': 287,
        'expired_while_away': false,
        'updated_at': nowUtc.toIso8601String(),
      };
      var focusDone = false;
      var closurePostCalls = 0;

      final api = VirtualMumApiClient(
        baseUrl: 'http://localhost:8000',
        client: MockClient((req) async {
          final path = req.url.path;
          if (path.endsWith('/focus-sessions/active')) {
            return http.Response.bytes(
              utf8.encode(jsonEncode({'session': liveSession})),
              200,
            );
          }
          if (path.contains('/focus-sessions/') && req.method == 'PATCH') {
            final body = jsonDecode(req.body) as Map<String, dynamic>;
            Map<String, dynamic>? respSession = liveSession;
            if (body['action'] == 'pause' && liveSession != null) {
              liveSession = {
                ...liveSession!,
                'status': 'paused',
                'paused_at': DateTime.now().toUtc().toIso8601String(),
              };
              respSession = liveSession;
            } else if (body['action'] == 'finish' && liveSession != null) {
              focusDone = true;
              respSession = {
                ...liveSession!,
                'status': 'completed',
                'outcome': body['outcome'] ?? 'done',
                'ended_at': DateTime.now().toUtc().toIso8601String(),
              };
              liveSession = null;
            }
            return http.Response.bytes(
              utf8.encode(jsonEncode({'session': respSession})),
              200,
            );
          }
          if (path.endsWith('/daily-closure') && req.method == 'GET') {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'plan_date': todayStr,
                  'tomorrow_date': tomorrowStr,
                  'completed_count': 0,
                  'incomplete_count': 1,
                  'focus_sessions_count': focusDone ? 1 : 0,
                  'focus_minutes_total': focusDone ? 5 : 0,
                  'focus_seconds_total': focusDone ? 300 : 0,
                  'active_focus_session': liveSession,
                  'completed_items': [],
                  'incomplete_items': [
                    {
                      'id': 'dp-phys-1',
                      'plan_date': todayStr,
                      'category': 'مذاكرة',
                      'details': 'حل مسائل فيزياء',
                      'has_linked_reminder': false,
                    },
                  ],
                  'tomorrow_items': [],
                  'existing_closure': null,
                  'has_sufficient_data': true,
                }),
              ),
              200,
            );
          }
          if (path.endsWith('/daily-closure') && req.method == 'POST') {
            closurePostCalls++;
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'plan_date': todayStr,
                  'tomorrow_date': tomorrowStr,
                  'completed_count': 0,
                  'incomplete_count': 0,
                  'focus_sessions_count': 0,
                  'focus_minutes_total': 0,
                  'active_focus_session': liveSession,
                  'completed_items': [],
                  'incomplete_items': [],
                  'tomorrow_items': [],
                  'existing_closure': null,
                  'has_sufficient_data': true,
                  'saved': true,
                }),
              ),
              200,
            );
          }
          return http.Response('{}', 200);
        }),
      );

      final focusCtrl = FocusSessionController(apiClient: api, userId: 'u-clos');
      await focusCtrl.restore();
      var openedSheet = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: SingleChildScrollView(
                child: DailyClosureCard(
                  apiClient: api,
                  userId: 'u-clos',
                  planDate: todayStr,
                  focusController: focusCtrl,
                  onOpenFocusSession: () => openedSheet = true,
                  onClose: () {},
                  onSaved: () {},
                  onAddTaskSuggested: () {},
                  onStartFocusSuggested: () {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Active session is NEVER shown as completed "1 (0 د)"
      expect(find.text('جلسات التركيز: مفيش جلسات مكتملة لسه'), findsOneWidget);
      expect(find.textContaining('1 (0 د)'), findsNothing);
      expect(find.textContaining('جلسة جارية: 1 — متبقي'), findsOneWidget);
      expect(find.text('ارجع للجلسة'), findsOneWidget);

      await tester.tap(find.text('ارجع للجلسة'));
      await tester.pumpAndSettle();
      expect(openedSheet, isTrue);

      // 2. Paused session stays excluded from completed count
      await focusCtrl.pause();
      await tester.pumpAndSettle();
      expect(find.text('جلسات التركيز: مفيش جلسات مكتملة لسه'), findsOneWidget);
      expect(find.textContaining('جلسة متوقفة مؤقتًا: 1 — متبقي'), findsOneWidget);

      // 3. Moving task linked to open session warns and waits for explicit approval
      await tester.tap(find.text('نقل للغد'));
      await tester.pumpAndSettle();
      expect(find.textContaining('هذه المهمة مرتبطة بجلسة تركيز مفتوحة حاليًا'), findsOneWidget);

      await tester.tap(find.text('حفظ خطة الغد'));
      await tester.pumpAndSettle();
      expect(find.text('تنبيه قبل نقل المهمة'), findsOneWidget);
      await tester.tap(find.text('إلغاء'));
      await tester.pumpAndSettle();
      expect(closurePostCalls, 0);
      expect(focusCtrl.activeSession?.status, 'paused');

      // Explicit confirmation saves closure WITHOUT stopping the open focus session
      await tester.tap(find.text('حفظ خطة الغد'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('نعم، انقل المهمة'));
      await tester.pumpAndSettle();
      expect(closurePostCalls, 1);
      expect(focusCtrl.activeSession?.id, 'foc-closure-1');
      expect(focusCtrl.activeSession?.status, 'paused');

      // 4. Completing with "done" reloads summary -> shows 1 (5 د) and removes active banner
      await focusCtrl.finish('done');
      await tester.pumpAndSettle();
      expect(find.text('جلسات التركيز: 1 (5 د)'), findsOneWidget);
      expect(find.text('ارجع للجلسة'), findsNothing);

      focusCtrl.dispose();
    },
  );

  testWidgets(
    'Feature 2 Acceptance: Break Down Task never saves before approval, edits/reorders/persists across reload, lets user pick non-first step in Focus, and never auto-completes parent task',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final today = DateTime.now();
      final todayStr =
          '${today.year}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}';

      List<Map<String, dynamic>> storedSteps = [];
      var parentIsDone = false;
      var stepPatchCalls = 0;
      var toggleParentCalls = 0;
      Map<String, dynamic>? capturedFocusStart;

      final api = VirtualMumApiClient(
        baseUrl: 'http://localhost:8000',
        client: MockClient((req) async {
          final path = req.url.path;
          if (path.endsWith('/daily-brief')) {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'period': 'morning',
                  'headline': 'جاهز ليوم هادي',
                  'message': 'يوم منظم',
                  'checkin_question': 'إيه أول خطوة؟',
                  'pending_reminders_count': 0,
                  'habits_count': 0,
                  'top_streak': 0,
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
                    'weekly_review_enabled': true,
                    'completed_reminders_7d': 0,
                    'completed_plan_items_7d': 0,
                    'snoozed_reminders_7d': 0,
                    'total_snoozes_7d': 0,
                    'focus_sessions_7d': 0,
                    'focus_minutes_7d': 0,
                    'pending_reminders_total': 0,
                    'mood_checkins_7d': 0,
                    'mood_breakdown': {},
                    'best_habit_streak': 0,
                    'active_habits_count': 0,
                    'insufficient_data': true,
                  },
                }),
              ),
              200,
            );
          }
          if (path.endsWith('/habits')) {
            return http.Response('{"habits": []}', 200);
          }
          if (path.endsWith('/moods')) {
            return http.Response('{"moods": []}', 200);
          }
          if (path.endsWith('/prayer-times')) {
            return http.Response('{"detail": "skip"}', 404);
          }
          if (path.endsWith('/focus-sessions/active')) {
            return http.Response('{"session": null}', 200);
          }
          if (path.endsWith('/daily-plan')) {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'plan_date': todayStr,
                  'items': [
                    {
                      'id': 'dp-bk-1',
                      'plan_date': todayStr,
                      'category': 'فيزياء',
                      'details': 'مراجعة الفصل الخامس',
                      'remind_at_time': null,
                      'remind_enabled': false,
                      'reminder_id': null,
                      'is_done': parentIsDone,
                      'steps': storedSteps,
                      'position': 0,
                    },
                  ],
                  'azkar': [],
                }),
              ),
              200,
            );
          }
          if (path.endsWith('/tasks/breakdown')) {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'task_title': 'فيزياء: مراجعة الفصل الخامس',
                  'steps': [
                    {
                      'id': 'draft-1',
                      'title': 'اقرأ العناوين في 5 دقايق',
                      'is_done': false,
                      'position': 0,
                    },
                    {
                      'id': 'draft-2',
                      'title': 'لخّص أهم القوانين',
                      'is_done': false,
                      'position': 1,
                    },
                    {
                      'id': 'draft-3',
                      'title': 'حل 3 مسائل تثبيت',
                      'is_done': false,
                      'position': 2,
                    },
                  ],
                  'auto_saved': false,
                }),
              ),
              200,
            );
          }
          if (path.endsWith('/daily-plan/items/dp-bk-1/steps') &&
              req.method == 'PATCH') {
            stepPatchCalls++;
            final body = jsonDecode(req.body) as Map<String, dynamic>;
            storedSteps = ((body['steps'] as List<dynamic>))
                .map((e) => Map<String, dynamic>.from(e as Map))
                .toList();
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'item': {
                    'id': 'dp-bk-1',
                    'plan_date': todayStr,
                    'category': 'فيزياء',
                    'details': 'مراجعة الفصل الخامس',
                    'remind_enabled': false,
                    'is_done': parentIsDone,
                    'steps': storedSteps,
                    'position': 0,
                  },
                }),
              ),
              200,
            );
          }
          if (path.endsWith('/daily-plan/items/dp-bk-1') &&
              req.method == 'PATCH') {
            toggleParentCalls++;
            final body = jsonDecode(req.body) as Map<String, dynamic>;
            parentIsDone = body['is_done'] == true;
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'item': {
                    'id': 'dp-bk-1',
                    'plan_date': todayStr,
                    'category': 'فيزياء',
                    'details': 'مراجعة الفصل الخامس',
                    'remind_enabled': false,
                    'is_done': parentIsDone,
                    'steps': storedSteps,
                    'position': 0,
                  },
                }),
              ),
              200,
            );
          }
          if (path.endsWith('/focus-sessions') && req.method == 'POST') {
            capturedFocusStart = jsonDecode(req.body) as Map<String, dynamic>;
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'session': {
                    'id': 'foc-bk-1',
                    'user_id': 'u-bk',
                    'task_title': capturedFocusStart!['task_title'],
                    'source_type': 'daily_plan',
                    'source_id': 'dp-bk-1',
                    'step_text': capturedFocusStart!['step_text'],
                    'duration_minutes': 10,
                    'status': 'active',
                    'started_at': DateTime.now().toUtc().toIso8601String(),
                    'target_ends_at': DateTime.now()
                        .toUtc()
                        .add(const Duration(minutes: 10))
                        .toIso8601String(),
                    'remaining_seconds': 600,
                  },
                }),
              ),
              200,
            );
          }
          return http.Response('{}', 200);
        }),
      );

      final user = UserProfile.fromJson({
        'id': 'u-bk',
        'display_name': 'آية',
        'locale': 'ar_eg',
        'baseline_role': 'warm_companion',
        'user_gender': 'female',
      });
      final focusCtrl = FocusSessionController(apiClient: api, userId: 'u-bk');

      Future<void> pumpDaily() async {
        await tester.pumpWidget(
          MaterialApp(
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: Scaffold(
                body: DailyHubScreen(
                  apiClient: api,
                  user: user,
                  focusController: focusCtrl,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await pumpDaily();

      // 1. Open «قسّم المهمة» and cancel -> ZERO steps saved!
      await tester.ensureVisible(find.text('قسّم المهمة'));
      await tester.tap(find.text('قسّم المهمة'));
      await tester.pumpAndSettle();
      expect(find.text('اقرأ العناوين في 5 دقايق'), findsOneWidget);
      await tester.tap(find.text('إلغاء').last);
      await tester.pumpAndSettle();
      expect(stepPatchCalls, 0);
      expect(storedSteps, isEmpty);

      // 2. Reopen «قسّم المهمة», move step 2 up, delete step 3, approve -> persists
      await tester.tap(find.text('قسّم المهمة'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('تحريك للأعلى').first);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('حذف الخطوة').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('اعتماد الخطوات'));
      await tester.pumpAndSettle();
      expect(stepPatchCalls, 1);
      expect(storedSteps.length, 2);
      expect(storedSteps.first['title'], 'لخّص أهم القوانين');
      expect(find.text('0 من 2'), findsOneWidget);

      // 3. Reload DailyHubScreen -> steps persist across reload!
      await pumpDaily();
      expect(find.text('0 من 2'), findsOneWidget);
      expect(find.text('لخّص أهم القوانين'), findsOneWidget);

      // 4. Open Focus Session -> lets user explicitly pick Step 2 (NOT forced Step 1!)
      await tester.ensureVisible(find.text('تركيز'));
      await tester.tap(find.text('تركيز'));
      await tester.pumpAndSettle();
      expect(find.text('اختر الخطوة النشطة لهذه الجلسة:'), findsOneWidget);
      await tester.tap(find.text('2. اقرأ العناوين في 5 دقايق'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('ابدأ الجلسة الآن (10 د)'));
      await tester.pumpAndSettle();
      expect(capturedFocusStart?['step_text'], 'اقرأ العناوين في 5 دقايق');
      await tester.tap(find.byIcon(Icons.close_rounded).last);
      await tester.pumpAndSettle();

      // 5. Check off ALL steps -> never auto-completes parent when user declines
      await tester.ensureVisible(find.text('لخّص أهم القوانين'));
      await tester.tap(find.text('لخّص أهم القوانين'));
      await tester.pumpAndSettle();
      expect(find.text('1 من 2'), findsOneWidget);
      await tester.tap(find.text('اقرأ العناوين في 5 دقايق'));
      await tester.pumpAndSettle();
      expect(find.text('لا، خليها مفتوحة'), findsOneWidget);
      await tester.tap(find.text('لا، خليها مفتوحة'));
      await tester.pumpAndSettle();
      expect(find.text('2 من 2'), findsOneWidget);
      expect(parentIsDone, isFalse);
      expect(toggleParentCalls, 0);

      // 6. Responsive 390x844 mobile layout has zero overflow
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      focusCtrl.dispose();
    },
  );

  testWidgets(
    'Feature 3 Acceptance: Close the Day shows empty state, moves zero items before save, surfaces explicit reminder impact toggle, caps tomorrow priorities at 3, reopens idempotently, and fits 390x844 mobile',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final today = DateTime.now();
      final todayStr =
          '${today.year}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}';
      final tomorrow = today.add(const Duration(days: 1));
      final tomorrowStr =
          '${tomorrow.year}-${tomorrow.month.toString().padLeft(2, '0')}-${tomorrow.day.toString().padLeft(2, '0')}';

      var sufficientData = false;
      var closureSaveCalls = 0;
      Map<String, dynamic>? lastSavedClosurePayload;
      Map<String, dynamic>? existingClosureRecord;

      final api = VirtualMumApiClient(
        baseUrl: 'http://localhost:8000',
        client: MockClient((req) async {
          final path = req.url.path;
          if (path.endsWith('/daily-brief')) {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'period': 'evening',
                  'headline': 'مساء الخير',
                  'message': 'يوم منظم',
                  'checkin_question': 'تحب ترتب لبكرة؟',
                  'pending_reminders_count': 1,
                  'habits_count': 0,
                  'top_streak': 0,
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
                    'weekly_review_enabled': true,
                    'completed_reminders_7d': 1,
                    'completed_plan_items_7d': 1,
                    'snoozed_reminders_7d': 0,
                    'total_snoozes_7d': 0,
                    'focus_sessions_7d': 1,
                    'focus_minutes_7d': 10,
                    'pending_reminders_total': 1,
                    'mood_checkins_7d': 0,
                    'mood_breakdown': {},
                    'best_habit_streak': 0,
                    'active_habits_count': 0,
                    'insufficient_data': false,
                  },
                }),
              ),
              200,
            );
          }
          if (path.endsWith('/habits')) return http.Response('{"habits": []}', 200);
          if (path.endsWith('/moods')) return http.Response('{"moods": []}', 200);
          if (path.endsWith('/prayer-times')) return http.Response('{"detail": "skip"}', 404);
          if (path.endsWith('/focus-sessions/active')) {
            return http.Response('{"session": null}', 200);
          }
          if (path.endsWith('/daily-plan')) {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'plan_date': todayStr,
                  'items': const [],
                  'azkar': const [],
                }),
              ),
              200,
            );
          }
          if (path.endsWith('/daily-closure') && req.method == 'GET') {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'plan_date': todayStr,
                  'tomorrow_date': tomorrowStr,
                  'completed_count': sufficientData ? 1 : 0,
                  'incomplete_count': sufficientData ? 2 : 0,
                  'focus_sessions_count': sufficientData ? 1 : 0,
                  'focus_minutes_total': sufficientData ? 10 : 0,
                  'completed_items': const [],
                  'incomplete_items': sufficientData
                      ? [
                          {
                            'id': 'cl-1',
                            'plan_date': todayStr,
                            'category': 'كيمياء',
                            'details': 'مراجعة المعادلات',
                            'remind_at_time': '20:00',
                            'remind_enabled': true,
                            'reminder_id': 'rem-cl-1',
                            'has_linked_reminder': true,
                            'reminder_title': 'كيمياء: مراجعة المعادلات',
                          },
                          {
                            'id': 'cl-2',
                            'plan_date': todayStr,
                            'category': 'رياضة',
                            'details': 'تمارين خفيفة',
                            'remind_enabled': false,
                            'has_linked_reminder': false,
                          },
                        ]
                      : const [],
                  'tomorrow_items': const [],
                  'existing_closure': existingClosureRecord,
                  'has_sufficient_data': sufficientData,
                }),
              ),
              200,
            );
          }
          if (path.endsWith('/daily-closure') && req.method == 'POST') {
            closureSaveCalls++;
            lastSavedClosurePayload = jsonDecode(req.body) as Map<String, dynamic>;
            existingClosureRecord = {
              'id': 'closure-1',
              'closure_date': todayStr,
              'completed_count': 1,
              'incomplete_count': 2,
              'focus_sessions_count': 1,
              'focus_minutes_total': 10,
              'decisions': lastSavedClosurePayload!['decisions'],
              'tomorrow_priorities': lastSavedClosurePayload!['tomorrow_priorities'],
              'note': lastSavedClosurePayload!['note'],
            };
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'plan_date': todayStr,
                  'tomorrow_date': tomorrowStr,
                  'completed_count': 1,
                  'incomplete_count': 2,
                  'focus_sessions_count': 1,
                  'focus_minutes_total': 10,
                  'completed_items': const [],
                  'incomplete_items': const [],
                  'tomorrow_items': const [],
                  'existing_closure': existingClosureRecord,
                  'has_sufficient_data': true,
                  'saved': true,
                }),
              ),
              200,
            );
          }
          return http.Response('{}', 200);
        }),
      );

      final user = UserProfile.fromJson({
        'id': 'u-closure',
        'display_name': 'ليلى',
        'locale': 'ar_eg',
        'baseline_role': 'warm_companion',
        'user_gender': 'female',
      });

      Future<void> pumpDaily() async {
        await tester.pumpWidget(
          MaterialApp(
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: Scaffold(
                body: DailyHubScreen(apiClient: api, user: user),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      // 1. Empty state when insufficient data
      await pumpDaily();
      await tester.tap(find.text('اقفل اليوم'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('مفيش مهام أو جلسات تركيز مسجلة لليوم ده لسه'),
        findsOneWidget,
      );
      expect(find.text('إضافة مهمة لليوم'), findsOneWidget);
      await tester.tap(find.byTooltip('إغلاق اقفل اليوم'));
      await tester.pumpAndSettle();

      // 2. With factual data: pick «نقل للغد» on reminder-linked item -> explicit choice shown, ZERO saves before tapping save
      sufficientData = true;
      await pumpDaily();
      await tester.tap(find.text('اقفل اليوم'));
      await tester.pumpAndSettle();

      expect(find.text('المهام المكتملة: 1'), findsOneWidget);
      expect(find.text('غير المكتملة: 2'), findsOneWidget);
      expect(find.text('جلسات التركيز: 1 (10 د)'), findsOneWidget);

      await tester.tap(find.text('نقل للغد').first);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('هذه المهمة مربوطة بتذكير'),
        findsOneWidget,
      );
      expect(find.text('لا، اترك التذكير في موعده'), findsOneWidget);
      expect(find.text('نعم، انقل موعد التذكير مع المهمة'), findsOneWidget);
      expect(closureSaveCalls, 0);

      // Cancel / close without saving -> ZERO POST /daily-closure!
      await tester.tap(find.text('إغلاق'));
      await tester.pumpAndSettle();
      expect(closureSaveCalls, 0);

      // 3. Reopen, pick both tasks for tomorrow + add 3rd priority -> caps at 3, keep move_reminder=false, save
      await tester.tap(find.text('اقفل اليوم'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('نقل للغد').at(0));
      await tester.pumpAndSettle();
      await tester.tap(find.text('نقل للغد').at(1));
      await tester.pumpAndSettle();
      await tester.tap(find.text('أولوية للغد'));
      await tester.pumpAndSettle();
      expect(find.text('أولويات الغد (3 من 3 كحد أقصى):'), findsOneWidget);
      // Button disabled at 3/3
      final addBtn = tester.widget<ButtonStyleButton>(
        find.ancestor(
          of: find.text('أولوية للغد'),
          matching: find.bySubtype<ButtonStyleButton>(),
        ),
      );
      expect(addBtn.enabled, isFalse);

      await tester.enterText(
        find.widgetWithText(TextField, 'أولوية 3'),
        'مراجعة الأدب',
      );
      await tester.ensureVisible(find.text('حفظ خطة الغد'));
      await tester.tap(find.text('حفظ خطة الغد'));
      await tester.pumpAndSettle();

      expect(closureSaveCalls, 1);
      final decs = (lastSavedClosurePayload!['decisions'] as List<dynamic>);
      expect(decs.first['action'], 'tomorrow');
      expect(decs.first['move_reminder'], isFalse);
      final prios =
          (lastSavedClosurePayload!['tomorrow_priorities'] as List<dynamic>);
      expect(prios.length, 3);

      // 4. Reopen saved closure -> renders existing closure notice without duplicate creation
      await tester.tap(find.text('إغلاق'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('اقفل اليوم'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('تم حفظ إقفال سابق لهذا اليوم'),
        findsOneWidget,
      );

      // 5. Mobile 390x844 has zero overflow
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
}
