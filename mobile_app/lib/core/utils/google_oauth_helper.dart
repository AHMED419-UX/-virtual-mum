import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/api_client.dart';

/// Launches official Google OAuth sign-in or shows clear setup instructions if unconfigured.
Future<void> launchGoogleSignIn({
  required BuildContext context,
  required VirtualMumApiClient apiClient,
  String? linkUserId,
  String locale = 'ar_eg',
  String baselineRole = 'warm_companion',
  String userGender = 'unspecified',
  int? age,
  String voiceGender = 'female',
  bool termsAccepted = false,
}) async {
  try {
    final cfg = await apiClient.getAuthConfig();
    final enabled = (cfg['google_oauth_configured'] as bool?) ?? false;
    if (!enabled) {
      if (!context.mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('تفعيل تسجيل الدخول بحساب Google'),
          content: const Text(
            'زر Google Sign-In جاهز في الكود، ولكي يفتح صفحة Google الرسمية يحتاج إضافة مفتاحين مجانيين من Google Cloud Console داخل إعدادات Vercel Environment Variables:\n\n'
            '• GOOGLE_CLIENT_ID\n'
            '• GOOGLE_CLIENT_SECRET\n\n'
            'ويمكنك الآن تسجيل اسمك وبريد Gmail في النموذج لبدء الاستخدام وحفظ بياناتك فوراً.',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('حسناً'),
            ),
          ],
        ),
      );
      return;
    }

    final uri = apiClient.buildGoogleLoginUri(
      linkUserId: linkUserId,
      locale: locale,
      baselineRole: baselineRole,
      userGender: userGender,
      age: age,
      voiceGender: voiceGender,
      termsAccepted: termsAccepted,
      redirectOrigin: kIsWeb ? Uri.base.origin : null,
    );
    await launchUrl(
      uri,
      mode: kIsWeb ? LaunchMode.platformDefault : LaunchMode.externalApplication,
      webOnlyWindowName: '_self',
    );
  } catch (e) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(friendlyUiError(e, fallback: 'تعذر بدء تسجيل الدخول عبر Google.'))),
    );
  }
}
