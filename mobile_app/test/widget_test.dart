import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:virtual_mum_app/core/api/api_client.dart';
import 'package:virtual_mum_app/core/models/models.dart';
import 'package:virtual_mum_app/main.dart';

void main() {
  testWidgets(
    'Virtual Mum onboarding, roasting mode, typing dots, and long-wait tips test',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final chatCompleter = Completer<http.Response>();

      final mockHttp = MockClient((request) async {
        final path = request.url.path;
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
        return http.Response(jsonEncode({}), 200);
      });

      final apiClient = VirtualMumApiClient(
        baseUrl: 'http://127.0.0.1:8000',
        client: mockHttp,
      );

      // 1. Onboarding includes Roasting / العصبي mode
      await tester.pumpWidget(
        VirtualMumApp(
          key: const ValueKey('onboarding'),
          apiClientOverride: apiClient,
          enableNotifications: false,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Virtual Mum'), findsOneWidget);
      expect(find.text('تسجيل الدخول بحساب Google'), findsOneWidget);
      expect(find.text('العصبي / Roasting 🔥'), findsOneWidget);

      // 2. Signed-in home shell shows Roasting toggle and 3-dot + long-wait tips UX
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
      );

      await tester.pumpWidget(
        VirtualMumApp(
          key: const ValueKey('home'),
          apiClientOverride: apiClient,
          initialUserOverride: demoUser,
          enableNotifications: false,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('العصبي 🔥'), findsOneWidget);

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

      // Navigate tabs
      await tester.tap(find.text('التذكيرات'));
      await tester.pumpAndSettle();
      expect(find.text('Smart Reminders'), findsOneWidget);
      expect(find.text('إشعارات Gmail وحساب Google'), findsOneWidget);
      expect(find.text('أرسل لـ Gmail'), findsOneWidget);

      await tester.tap(find.text('الذاكرة'));
      await tester.pumpAndSettle();
      expect(find.text('Adaptive Personality'), findsOneWidget);
    },
  );
}
