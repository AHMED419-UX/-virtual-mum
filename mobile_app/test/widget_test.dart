import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:virtual_mum_app/core/api/api_client.dart';
import 'package:virtual_mum_app/core/models/models.dart';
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
                'top_streak': 3,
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
      expect(find.text('تسجيل الدخول بحساب Google'), findsOneWidget);
      expect(find.text('ولد 👨'), findsOneWidget);
      expect(find.text('بنت 👩'), findsOneWidget);
      expect(find.text('صوت بنت 👩'), findsOneWidget);
      expect(find.text('صوت ولد 👨'), findsOneWidget);
      expect(find.text('جرّب الصوت 🔊'), findsOneWidget);
      expect(find.text('العصبي / Roasting 🔥'), findsOneWidget);
      expect(find.text('10-12 طفولة'), findsNothing);
      expect(find.text('سياسة الخصوصية'), findsOneWidget);
      expect(find.text('شروط الاستخدام'), findsOneWidget);
      expect(find.text('تواصل معنا'), findsOneWidget);

      // Selecting <18 updates minor safety banner & guardian consent card automatically
      await tester.tap(find.text('13-17 مراهقة'));
      await tester.pump();
      expect(find.textContaining('مراهقة (16 سنة)'), findsOneWidget);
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

      // Send a quick prompt and observe 3-dot typing indicator
      await tester.tap(find.text('فكرني بكرة الساعة 8 أذاكر'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('بيكتبلك...'), findsOneWidget);

      // After > 4 seconds, long-wait message and tips appear
      await tester.pump(const Duration(seconds: 5));
      expect(find.textContaining('It will take a long time'), findsOneWidget);

      // Complete the chat request
      chatCompleter.complete(
        http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'reply': 'قوم ذاكر يلا بدل الكسل ده!',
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
      expect(find.text('قوم ذاكر يلا بدل الكسل ده!'), findsOneWidget);
      expect(find.text('بيكتبلك...'), findsNothing);
      expect(find.text('استماع 👩'), findsOneWidget);
      expect(find.byTooltip('تسجيل صوت'), findsOneWidget);

      // Toggle companion voice from Female to Male live
      await tester.tap(find.text('صوت بنت'));
      await tester.pumpAndSettle();
      expect(find.text('صوت ولد'), findsOneWidget);
      expect(find.text('استماع 👨'), findsOneWidget);

      // Navigate tabs
      await tester.tap(find.text('التذكيرات'));
      await tester.pumpAndSettle();
      expect(find.text('Smart Reminders'), findsOneWidget);
      expect(find.text('إشعارات Gmail وحساب Google'), findsOneWidget);
      final remScroll = find.descendant(
        of: find.byType(RemindersScreen),
        matching: find.byType(Scrollable),
      ).first;
      await tester.scrollUntilVisible(
        find.text('أرسل لـ Gmail'),
        250,
        scrollable: remScroll,
      );
      expect(find.text('أرسل لـ Gmail'), findsOneWidget);
      expect(find.text('تركيز 10 دقايق'), findsOneWidget);

      await tester.tap(find.text('يومي'));
      await tester.pumpAndSettle();
      expect(find.text('العادات اليومية وسلسلة الإنجاز 🔥'), findsOneWidget);
      final dailyScroll = find.descendant(
        of: find.byType(DailyHubScreen),
        matching: find.byType(Scrollable),
      ).first;
      await tester.scrollUntilVisible(
        find.text('ملخص الأسبوع (Weekly Insights)'),
        250,
        scrollable: dailyScroll,
      );
      expect(find.text('ملخص الأسبوع (Weekly Insights)'), findsOneWidget);

      await tester.tap(find.text('الذاكرة'));
      await tester.pumpAndSettle();
      expect(find.text('Adaptive Personality'), findsOneWidget);

      await tester.tap(find.text('الأمان والرادار'));
      await tester.pumpAndSettle();
      final safetyScroll = find.descendant(
        of: find.byType(SafetySocialScreen),
        matching: find.byType(Scrollable),
      ).first;
      await tester.scrollUntilVisible(
        find.text('تصدير بياناتي JSON'),
        300,
        scrollable: safetyScroll,
      );
      expect(find.text('تصدير بياناتي JSON'), findsOneWidget);
      expect(find.text('حذف حسابي نهائياً'), findsOneWidget);
      expect(find.text('سياسة الخصوصية'), findsOneWidget);
      expect(find.text('شروط الاستخدام'), findsOneWidget);
      expect(find.text('تواصل معنا'), findsOneWidget);
      expect(find.text('إحصائيات النظام (Analytics)'), findsNothing);
    },
  );
}
