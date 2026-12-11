import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/api/api_client.dart';
import '../../core/models/models.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/google_oauth_helper.dart';

class OnboardingScreen extends StatefulWidget {
  final VirtualMumApiClient apiClient;
  final void Function(UserProfile user, String baseUrl) onCompleted;
  final String? initialAuthError;

  const OnboardingScreen({
    super.key,
    required this.apiClient,
    required this.onCompleted,
    this.initialAuthError,
  });

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  late final TextEditingController _urlController;
  String _locale = 'ar_eg';
  String _baselineRole = 'warm_companion';
  bool _locationConsent = false;
  bool _radarOptIn = false;
  bool _ageVerified18 = false;
  bool _submitting = false;
  bool _googleLoading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _error = widget.initialAuthError;
    const envUrl = String.fromEnvironment('API_BASE_URL');
    final isHostedWeb = kIsWeb &&
        Uri.base.host != 'localhost' &&
        Uri.base.host != '127.0.0.1';
    final defaultUrl = envUrl.isNotEmpty
        ? envUrl
        : isHostedWeb
            ? Uri.base.origin
            : ((!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
                  ? 'http://10.0.2.2:8000'
                  : 'http://127.0.0.1:8000');
    _urlController = TextEditingController(
      text: widget.apiClient.baseUrl.isNotEmpty
          ? widget.apiClient.baseUrl
          : defaultUrl,
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _urlController.dispose();
    super.dispose();
  }

  Future<void> _signInWithGoogle() async {
    setState(() {
      _googleLoading = true;
      _error = null;
    });
    try {
      widget.apiClient.baseUrl = _urlController.text.trim();
      await launchGoogleSignIn(
        context: context,
        apiClient: widget.apiClient,
        locale: _locale,
        baselineRole: _baselineRole,
      );
    } finally {
      if (mounted) setState(() => _googleLoading = false);
    }
  }

  Future<void> _submit() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'من فضلك اكتب اسمك أو اللقب المفضل لك');
      return;
    }
    final notifEmail = _emailController.text.trim();
    if (notifEmail.isNotEmpty && (!notifEmail.contains('@') || !notifEmail.contains('.'))) {
      setState(() => _error = 'يرجى إدخال بريد Gmail صحيح أو ترك الخانة فارغة');
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });

    try {
      final baseUrl = _urlController.text.trim();
      widget.apiClient.baseUrl = baseUrl;
      final user = await widget.apiClient.createUser(
        displayName: name,
        locale: _locale,
        baselineRole: _baselineRole,
        radarOptIn: _radarOptIn,
        locationConsent: _locationConsent,
        ageVerified18: _ageVerified18,
        notificationEmail: notifEmail.isEmpty ? null : notifEmail,
        emailNotifications: notifEmail.isNotEmpty,
      );
      widget.onCompleted(user, baseUrl);
    } catch (e) {
      setState(() => _error = 'تعذر الاتصال بالخادم: $e');
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 12),
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppTheme.coral.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: const Icon(
                      Icons.favorite_rounded,
                      color: AppTheme.coral,
                      size: 30,
                    ),
                  ),
                  const SizedBox(width: 14),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Virtual Mum',
                          style: TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.cream,
                          ),
                        ),
                        Text(
                          'Your Personal AI Life Companion',
                          style: TextStyle(color: AppTheme.mutedText),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'تطبيق لا يكتفي بتذكيرك بما عليك فعله، بل يتذكرك أنت أيضًا ❤️',
                        style: TextStyle(
                          color: AppTheme.teal,
                          fontWeight: FontWeight.w600,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 14),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: _googleLoading ? null : _signInWithGoogle,
                          style: FilledButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: Colors.black87,
                            padding: const EdgeInsets.symmetric(vertical: 13),
                          ),
                          icon: _googleLoading
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.g_mobiledata_rounded, size: 28),
                          label: const Text(
                            'تسجيل الدخول بحساب Google',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'يربط بياناتك وذكرياتك بين الموبايل والكمبيوتر مع إشعارات Gmail',
                        style: TextStyle(color: AppTheme.mutedText, fontSize: 11),
                      ),
                      const Divider(height: 26),
                      TextField(
                        controller: _nameController,
                        decoration: const InputDecoration(
                          labelText: 'الاسم أو اللقب المفضل (Display Name)',
                          hintText: 'مثال: أحمد / سارة',
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _emailController,
                        keyboardType: TextInputType.emailAddress,
                        decoration: const InputDecoration(
                          labelText: 'بريد Gmail لاستلام التذكيرات (اختياري)',
                          hintText: 'name@gmail.com',
                        ),
                      ),
                      const SizedBox(height: 14),
                      DropdownButtonFormField<String>(
                        initialValue: _locale,
                        decoration: const InputDecoration(
                          labelText: 'لغة التواصل المفضلة',
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: 'ar_eg',
                            child: Text('العربية (لهجة مصرية / ودودة)'),
                          ),
                          DropdownMenuItem(
                            value: 'ar',
                            child: Text('العربية الفصحى'),
                          ),
                          DropdownMenuItem(
                            value: 'en',
                            child: Text('English'),
                          ),
                        ],
                        onChanged: (v) {
                          if (v != null) setState(() => _locale = v);
                        },
                      ),
                      const SizedBox(height: 14),
                      const Text(
                        'نبرة البداية (تتكيف معك تلقائيًا بمرور الوقت):',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          ChoiceChip(
                            label: const Text('دافئة ورعاية ❤️'),
                            selected: _baselineRole == 'warm_companion',
                            onSelected: (_) =>
                                setState(() => _baselineRole = 'warm_companion'),
                          ),
                          ChoiceChip(
                            label: const Text('صديق مرح 😄'),
                            selected: _baselineRole == 'encouraging_friend',
                            onSelected: (_) => setState(
                              () => _baselineRole = 'encouraging_friend',
                            ),
                          ),
                          ChoiceChip(
                            label: const Text('عملي هادئ 📋'),
                            selected: _baselineRole == 'calm_organizer',
                            onSelected: (_) =>
                                setState(() => _baselineRole = 'calm_organizer'),
                          ),
                          ChoiceChip(
                            label: const Text('العصبي / Roasting 🔥'),
                            selected: _baselineRole == 'roasting_mum',
                            onSelected: (_) =>
                                setState(() => _baselineRole = 'roasting_mum'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'الخصوصية والموافقات (Consent First)',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                        ),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('موافقة مشاركة الموقع للطوارئ (SOS)'),
                        subtitle: const Text(
                          'تُستخدم فقط عند تفعيل زر الاستغاثة',
                        ),
                        value: _locationConsent,
                        onChanged: (v) => setState(() => _locationConsent = v),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('تفعيل رادار الأصدقاء (Friend Radar)'),
                        subtitle: const Text(
                          'يظهر المسافة التقريبية فقط بدون إحداثيات دقيقة',
                        ),
                        value: _radarOptIn,
                        onChanged: (v) => setState(() {
                          _radarOptIn = v;
                          if (!v) _ageVerified18 = false;
                        }),
                      ),
                      if (_radarOptIn)
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('أؤكد أن عمري 18 عاماً فأكثر'),
                          subtitle: const Text('مطلوب لتفعيل رادار الأصدقاء بأمان'),
                          value: _ageVerified18,
                          onChanged: (v) => setState(() => _ageVerified18 = v),
                        ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _urlController,
                        decoration: const InputDecoration(
                          labelText: 'Backend API URL (FastAPI)',
                          hintText: 'http://10.0.2.2:8000',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  style: const TextStyle(color: AppTheme.danger),
                ),
              ],
              const SizedBox(height: 18),
              ElevatedButton.icon(
                onPressed: _submitting ? null : _submit,
                icon: _submitting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.arrow_forward_rounded),
                label: const Text('ابدأ رحلتك مع Virtual Mum'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
