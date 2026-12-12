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
import 'package:virtual_mum_app/features/daily/daily_hub_screen.dart';
import 'package:virtual_mum_app/features/reminders/reminders_screen.dart';
import 'package:virtual_mum_app/features/safety_social/safety_social_screen.dart';
import 'package:virtual_mum_app/main.dart';

void main() {
  testWidgets(
    'Virtual Mum onboarding, roasting mode, typing dots, and long-wait tips test',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final chatCompleter = Completer<http.Response>();

      final mockHttp = MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/chat/stream')) {
          return http.Response('{"detail": "use /chat fallback in test"}', 501);
        }
        if (path.endsWith('/chat')) {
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
        if (path.endsWith('/reminders')) {
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'reminders': [
                  {
                    'id': 'r1',
                    'title': 'مراجعة المشروع',
                    'due_at': '2026-12-12T20:00:00Z',
                    'status': 'pending',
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
        if (path.endsWith('/send-email')) {
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'reminder': {
                  'id': 'r1',
                  'title': 'مراجعة المشروع',
                  'due_at': '2026-12-12T20:00:00Z',
                  'status': 'pending',
                  'snooze_count': 0,
                  'pass_count': 0,
                  'email_sent_at': '2026-12-11T16:00:00Z',
                },
                'email_notification': {
                  'sent': true,
                  'reason': 'sent',
                  'recipient': 'ahmed@gmail.com',
                },
              }),
            ),
            200,
          );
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
        if (path.endsWith('/tts')) {
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'audio_base64': 'UklGRg==',
                'mime_type': 'audio/wav',
                'voice_id': 'ar-eg-assistant-12',
                'model': 'gemini-3.8-flash-lite-tts',
              }),
            ),
            200,
          );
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

      // 1. Onboarding includes cosmic backdrop, gender, age, AI voice selector, and Roasting mode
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
      expect(find.text('الدخول بحساب Google (أو استرجاع بياناتك)'), findsOneWidget);
      expect(find.text('Backend API URL (FastAPI)'), findsNothing);
      expect(find.text('تخصيص الشخصية والسن والصوت (اختياري)'), findsOneWidget);
      expect(find.text('10-12 طفولة'), findsNothing);
      expect(find.text('سياسة الخصوصية'), findsOneWidget);
      expect(find.text('شروط الاستخدام'), findsOneWidget);
      expect(find.text('تواصل معنا'), findsOneWidget);

      // Expand optional customization drawer on Onboarding to verify controls
      final onboardingScroll = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        find.text('تخصيص الشخصية والسن والصوت (اختياري)'),
        200,
        scrollable: onboardingScroll,
      );
      await tester.tap(find.text('تخصيص الشخصية والسن والصوت (اختياري)'));
      await tester.pumpAndSettle();
      expect(find.text('ولد 👨'), findsOneWidget);
      expect(find.text('بنت 👩'), findsOneWidget);
      expect(find.text('صوت بنت 👩'), findsOneWidget);
      expect(find.text('صوت ولد 👨'), findsOneWidget);
      expect(find.text('جرّب الصوت 🔊'), findsOneWidget);
      expect(find.text('وضع العصبي 🔥'), findsOneWidget);

      // Expanding optional settings verifies 18+ Radar switch starts OFF even for age=20
      await tester.scrollUntilVisible(
        find.text('إعدادات إضافية والخصوصية (اختياري)'),
        250,
        scrollable: onboardingScroll,
      );
      await tester.tap(find.text('إعدادات إضافية والخصوصية (اختياري)'));
      await tester.pumpAndSettle();
      final age18Switch = find.widgetWithText(
        SwitchListTile,
        'أؤكد أن عمري 18 عاماً فأكثر',
      );
      expect(age18Switch, findsOneWidget);
      expect(tester.widget<SwitchListTile>(age18Switch).value, isFalse);

      // Typing age < 13 displays inline Arabic error immediately
      await tester.scrollUntilVisible(
        find.text('السن (علشان الأسلوب يناسبك):'),
        -250,
        scrollable: onboardingScroll,
      );
      await tester.enterText(
        find.widgetWithText(TextField, '20'),
        '11',
      );
      await tester.pump();
      expect(
        find.text('الحد الأدنى للعمر المسموح به هو 13 عاماً (أدخل 13 فأكثر).'),
        findsOneWidget,
      );

      // Selecting <18 updates minor safety banner & guardian consent card automatically
      await tester.scrollUntilVisible(
        find.text('13-17 مراهقة'),
        150,
        scrollable: onboardingScroll,
      );
      await tester.tap(find.text('13-17 مراهقة'));
      await tester.pump();
      expect(find.textContaining('مراهقة (16 سنة)'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('إقرار موافقة ولي الأمر (13 – 17 عاماً)'),
        250,
        scrollable: onboardingScroll,
      );
      expect(find.text('إقرار موافقة ولي الأمر (13 – 17 عاماً)'), findsOneWidget);

      // 2. Signed-in home shell shows Roasting toggle, male/female voice switcher, and 3-dot + long-wait tips UX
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

      expect(find.text('العصبي 🔥'), findsOneWidget);
      expect(find.text('صوت بنت'), findsOneWidget);
      expect(find.text('الذاكرة مفعّلة'), findsOneWidget);
      expect(find.text('Memory'), findsNothing);

      // Send a quick prompt and observe 3-dot typing indicator
      await tester.tap(find.text('فكرني بكرة الساعة 8 أذاكر'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('بيكتبلك...'), findsOneWidget);

      // After > 4 seconds, long-wait message and tips appear in pure Arabic
      await tester.pump(const Duration(seconds: 5));
      expect(find.textContaining('قد يستغرق الرد وقتاً أطول قليلاً'), findsOneWidget);
      expect(find.textContaining('It will take a long time'), findsNothing);

      // Complete the chat request with an API-backed created reminder
      chatCompleter.complete(
        http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'reply': 'قوم **ذاكر** يلا بدل الكسل ده!',
              'is_incognito': false,
              'created_reminders': [
                {
                  'id': 'r99',
                  'title': 'مذاكرة الفيزياء',
                  'due_at': '2026-12-12T20:00:00+02:00',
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
      expect(find.text('قوم ذاكر يلا بدل الكسل ده!', findRichText: true), findsOneWidget);
      expect(find.text('✅ تم حفظ التذكير في قائمتك: مذاكرة الفيزياء'), findsOneWidget);
      expect(find.text('بيكتبلك...'), findsNothing);
      expect(find.text('استماع 👩'), findsOneWidget);
      expect(find.byTooltip('تسجيل صوت'), findsOneWidget);

      // Toggle companion voice from Female to Male live
      await tester.tap(find.text('صوت بنت'));
      await tester.pumpAndSettle();
      expect(find.text('صوت ولد'), findsOneWidget);
      expect(find.text('استماع 👨'), findsOneWidget);

      // Navigate tabs (Mobile view)
      await tester.tap(find.text('التذكيرات'));
      await tester.pumpAndSettle();
      expect(find.text('التذكيرات الذكية'), findsOneWidget);
      expect(find.text('Smart Reminders'), findsNothing);
      expect(find.text('مزامنة التقويم'), findsOneWidget);
      // Verify ISO timestamp was formatted cleanly into readable Arabic
      expect(find.textContaining('2026-12-12T20:00:00Z'), findsNothing);
      final remScroll = find.descendant(
        of: find.byType(RemindersScreen),
        matching: find.byType(Scrollable),
      ).first;
      await tester.scrollUntilVisible(
        find.text('أضف لتقويم Google'),
        250,
        scrollable: remScroll,
      );
      expect(find.text('أضف لتقويم Google'), findsOneWidget);
      expect(find.text('تركيز 10 دقايق'), findsOneWidget);

      await tester.tap(find.text('يومي'));
      await tester.pumpAndSettle();
      expect(find.text('اسمع رسالة الصباح 🎧'), findsOneWidget);
      expect(find.textContaining('أمي فخورة بيك'), findsOneWidget);
      expect(find.text('العادات اليومية وسلسلة الإنجاز 🔥'), findsOneWidget);
      final dailyScroll = find.descendant(
        of: find.byType(DailyHubScreen),
        matching: find.byType(Scrollable),
      ).first;
      await tester.scrollUntilVisible(
        find.text('ملخص الأسبوع الذكي'),
        250,
        scrollable: dailyScroll,
      );
      expect(find.text('ملخص الأسبوع الذكي'), findsOneWidget);

      await tester.tap(find.text('الذاكرة'));
      await tester.pumpAndSettle();
      expect(find.text('الشخصية المتكيفة'), findsOneWidget);
      expect(find.text('Adaptive Personality'), findsNothing);

      await tester.tap(find.text('الأمان والرادار'));
      await tester.pumpAndSettle();
      expect(find.text('نظام الطوارئ والنجدة'), findsOneWidget);
      final safetyScroll = find.descendant(
        of: find.byType(SafetySocialScreen),
        matching: find.byType(Scrollable),
      ).first;
      await tester.scrollUntilVisible(
        find.text('تصدير بياناتي (JSON)'),
        300,
        scrollable: safetyScroll,
      );
      expect(find.text('تصدير بياناتي (JSON)'), findsOneWidget);
      expect(find.text('حذف كل البيانات'), findsOneWidget);
      expect(find.text('سياسة الخصوصية'), findsOneWidget);
      expect(find.text('شروط الاستخدام'), findsOneWidget);
      expect(find.text('تواصل معنا'), findsOneWidget);
      expect(find.text('إحصائيات النظام (Analytics)'), findsNothing);

      // 3. Desktop responsive layout uses NavigationRail & Guest warning before switching account
      tester.view.physicalSize = const Size(1280, 820);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      const guestUser = UserProfile(
        id: 'u-guest',
        displayName: 'زائر',
        locale: 'ar_eg',
        baselineRole: 'warm_companion',
        radarOptIn: false,
        incognitoDefault: false,
        locationConsent: false,
        googleLinked: false,
        termsAcceptedAt: '2026-12-12T10:00:00Z',
      );
      await tester.pumpWidget(
        VirtualMumApp(
          key: const ValueKey('desktop-guest'),
          apiClientOverride: apiClient,
          initialUserOverride: guestUser,
          enableNotifications: false,
          enableAmbientMotion: false,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(NavigationRail), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);

      // Tapping logout as guest warns about data loss & offers Google linking
      await tester.tap(find.byTooltip('تبديل الحساب'));
      await tester.pumpAndSettle();
      expect(find.textContaining('تحذير قبل الخروج من حساب الزائر'), findsOneWidget);
      expect(find.text('ربط بحساب Google الآن'), findsOneWidget);
      await tester.tap(find.text('إلغاء'));
      await tester.pumpAndSettle();

      // Verify Arabic date formatter avoids raw ISO strings
      final formatted = formatArabicDueDate(
        '2026-12-12T20:00:00+02:00',
        nowOverride: DateTime(2026, 12, 12, 14, 0),
      );
      expect(formatted, contains('اليوم'));
    },
  );
}
