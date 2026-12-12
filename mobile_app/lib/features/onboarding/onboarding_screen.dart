import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../../core/api/api_client.dart';
import '../../core/models/models.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/google_oauth_helper.dart';
import '../../core/utils/voice_helper.dart';
import '../../core/widgets/cosmic_backdrop.dart';
import '../../core/widgets/legal_support_sheets.dart';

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
  final _ageController = TextEditingController(text: '20');
  String _locale = 'ar_eg';
  String _baselineRole = 'warm_companion';
  String _userGender = 'male';
  int _age = 20;
  String? _ageInlineWarning;
  String _voiceGender = 'female';
  bool _locationConsent = false;
  bool _radarOptIn = false;
  bool _ageVerified18 = false;
  bool _termsAccepted = false;
  bool _guardianConsent = false;
  bool _submitting = false;
  bool _googleLoading = false;
  bool _previewingVoice = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _error = widget.initialAuthError;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _ageController.dispose();
    super.dispose();
  }

  void _setAge(int nextAge) {
    final clamped = nextAge.clamp(13, 99);
    setState(() {
      _age = clamped;
      _ageInlineWarning = null;
      final txt = clamped.toString();
      if (_ageController.text != txt) {
        _ageController.text = txt;
      }
      if (clamped < 18) {
        _ageVerified18 = false;
        _radarOptIn = false;
      }
    });
  }

  String _ageStageDescription(int age, String gender) {
    final isFem = gender == 'female';
    if (age < 18) {
      return isFem
          ? 'مراهقة ($age سنة): دعم للدراسة وتنظيم الوقت بثقة ولطف، مع إغلاق الرادار والموقع لحمايتك 🔒.'
          : 'مراهقة ($age سنة): دعم للدراسة وتنظيم الوقت بثقة، مع إغلاق الرادار والموقع لحمايتك 🔒.';
    }
    if (age <= 25) {
      return 'شباب وجامعة ($age سنة): أسلوب حيوي ومرح يوازن الدراسة والشغل وأهدافك، والرادار متاح اختيارياً.';
    }
    if (age <= 44) {
      return 'نضج ومسؤوليات ($age سنة): تنظيم عملي لضغوط العمل والبيت بدون إطالة.';
    }
    return 'حكمة وخبرة ($age سنة): نبرة هادئة عالية التقدير للراحة والمواعيد والصحة.';
  }

  Future<void> _previewVoice() async {
    if (_previewingVoice) {
      stopSpeaking();
      setState(() => _previewingVoice = false);
      return;
    }
    if (!kIsWeb) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('معاينة الصوت متاحة حالياً في نسخة الويب 🌐'),
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }
    setState(() => _previewingVoice = true);
    final name = _nameController.text.trim();
    final sample = _voiceGender == 'male'
        ? (_userGender == 'female'
            ? 'أهلاً بيكي${name.isNotEmpty ? " يا $name" : ""}! أنا صوتك الذكي في Virtual Mum ومعاكي يوم بيوم.'
            : 'أهلاً بيك${name.isNotEmpty ? " يا $name" : ""}! أنا صوتك الذكي في Virtual Mum ومعاك خطوة بخطوة.')
        : (_userGender == 'female'
            ? 'أهلاً بيكي${name.isNotEmpty ? " يا $name" : " يا بطلة"}! أنا مامتك الافتراضية وهفكرك دايماً بالخير.'
            : 'أهلاً بيك${name.isNotEmpty ? " يا $name" : " يا بطل"}! أنا مامتك الافتراضية وموجودة دايماً عشانك.');
    try {
      final res = await widget.apiClient.synthesizeSpeech(
        text: sample,
        voiceGender: _voiceGender,
        baselineRole: _baselineRole,
        locale: _locale,
      );
      final b64 = (res['audio_base64'] as String?) ?? '';
      final mime = (res['mime_type'] as String?) ?? 'audio/wav';
      if (b64.isNotEmpty && mounted) {
        final playRes = playAudioBase64(
          b64,
          mime,
          onEnded: () {
            if (mounted) setState(() => _previewingVoice = false);
          },
        );
        if (playRes == 'OK') return;
      }
    } catch (_) {
      // Fall back to improved browser voice synthesis below
    }
    if (!mounted) return;
    final fb = speakText(
      sample,
      preferredLang: _locale.startsWith('ar') ? 'ar-EG' : 'en-US',
      voiceGender: _voiceGender,
      onEnded: () {
        if (mounted) setState(() => _previewingVoice = false);
      },
    );
    if (fb != 'OK' && mounted) {
      setState(() => _previewingVoice = false);
    }
  }

  Future<void> _signInWithGoogle() async {
    setState(() {
      _googleLoading = true;
      _error = null;
    });
    try {
      await launchGoogleSignIn(
        context: context,
        apiClient: widget.apiClient,
        locale: _locale,
        baselineRole: _baselineRole,
        userGender: _userGender,
        age: _age,
        voiceGender: _voiceGender,
        termsAccepted: _termsAccepted,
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
    final parsedAge = int.tryParse(_ageController.text.trim());
    if (parsedAge == null || parsedAge < 13 || parsedAge > 110) {
      setState(() => _error = 'الحد الأدنى للعمر هو 13 عاماً (أدخل عمراً بين 13 و110)');
      return;
    }
    if (!_termsAccepted) {
      setState(() => _error = 'يرجى الموافقة على شروط الاستخدام وسياسة الخصوصية للمتابعة');
      return;
    }
    if (parsedAge < 18 && !_guardianConsent) {
      setState(() => _error = 'يرجى تأكيد موافقة ولي الأمر لمن هم بين 13 و17 عاماً');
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
      final baseUrl = widget.apiClient.baseUrl;
      final user = await widget.apiClient.createUser(
        displayName: name,
        locale: _locale,
        baselineRole: _baselineRole,
        userGender: _userGender,
        age: parsedAge,
        voiceGender: _voiceGender,
        radarOptIn: parsedAge >= 18 ? _radarOptIn : false,
        locationConsent: parsedAge >= 18 ? _locationConsent : false,
        ageVerified18: parsedAge >= 18 && _ageVerified18,
        termsAccepted: _termsAccepted,
        guardianConsent: parsedAge < 18 ? _guardianConsent : false,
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
    final isWide = MediaQuery.sizeOf(context).width >= 880;

    final heroBanner = GlassCard(
      glowColor: _baselineRole == 'roasting_mum'
          ? AppTheme.amberGlow
          : AppTheme.violet,
      padding: const EdgeInsets.all(18),
      child: Row(
        children: [
          Container(
            width: 58,
            height: 58,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const LinearGradient(
                colors: [AppTheme.coral, AppTheme.violet],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              boxShadow: [
                BoxShadow(
                  color: AppTheme.coral.withValues(alpha: 0.45),
                  blurRadius: 20,
                  spreadRadius: 2,
                ),
              ],
            ),
            child: const Icon(
              Icons.auto_awesome_rounded,
              color: Colors.white,
              size: 28,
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
                    fontSize: 26,
                    fontWeight: FontWeight.w900,
                    color: AppTheme.cream,
                    letterSpacing: 0.3,
                  ),
                ),
                SizedBox(height: 2),
                Text(
                  'تطبيق لا يكتفي بتذكيرك بما عليك فعله، بل يتذكرك أنت أيضًا ✨',
                  style: TextStyle(
                    color: AppTheme.mutedText,
                    fontSize: 12.5,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    final googleCard = GlassCard(
      glowColor: AppTheme.teal,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _googleLoading ? null : _signInWithGoogle,
              style: FilledButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: Colors.black87,
                padding: const EdgeInsets.symmetric(vertical: 13),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              icon: _googleLoading
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.g_mobiledata_rounded, size: 28),
              label: const Text(
                'الدخول بحساب Google (أو استرجاع بياناتك)',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'مزامنة كاملة لذكرياتك وتذكيراتك عبر أي هاتف أو كمبيوتر آخر.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppTheme.mutedText, fontSize: 11),
          ),
        ],
      ),
    );

    final identitySetupCard = GlassCard(
      glowColor: AppTheme.teal,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _nameController,
            decoration: const InputDecoration(
              labelText: 'الاسم أو اللقب المفضل',
              hintText: 'مثال: أحمد / سارة',
              prefixIcon: Icon(Icons.person_outline_rounded),
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'ابدأ فوراً باسمك والموافقة على الشروط — أو افتح التخصيص بالأسفل متى شئت.',
            style: TextStyle(color: AppTheme.mutedText, fontSize: 11.5),
          ),
          const SizedBox(height: 10),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            childrenPadding: const EdgeInsets.only(top: 6),
            shape: const Border(),
            title: const Text(
              'تخصيص الشخصية والسن والصوت (اختياري)',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
            ),
            subtitle: Text(
              'الافتراضي: ${_userGender == "male" ? "ولد" : "بنت"} • $_age سنة • ${_voiceGender == "male" ? "صوت ولد" : "صوت بنت"} — اضغط للتعديل',
              style: const TextStyle(color: AppTheme.teal, fontSize: 11),
            ),
            children: [
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: const Text(
                  'أنت:',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: _SelectablePillCard(
                      label: 'ولد 👨',
                      subtitle: 'مخاطبة مذكرة',
                      selected: _userGender == 'male',
                      accentColor: AppTheme.teal,
                      onTap: () => setState(() => _userGender = 'male'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _SelectablePillCard(
                      label: 'بنت 👩',
                      subtitle: 'مخاطبة مؤنثة',
                      selected: _userGender == 'female',
                      accentColor: AppTheme.coral,
                      onTap: () => setState(() => _userGender = 'female'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'السن (علشان الأسلوب يناسبك):',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                    ),
                  ),
                  SizedBox(
                    width: 92,
                    child: TextField(
                      controller: _ageController,
                      keyboardType: TextInputType.number,
                      textAlign: TextAlign.center,
                      decoration: const InputDecoration(
                        isDense: true,
                        suffixText: 'سنة',
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                      ),
                      onChanged: (val) {
                        final n = int.tryParse(val.trim());
                        setState(() {
                          if (n != null && n < 13) {
                            _ageInlineWarning =
                                'الحد الأدنى للعمر المسموح به هو 13 عاماً (أدخل 13 فأكثر).';
                          } else if (n != null && n > 110) {
                            _ageInlineWarning = 'أدخل عمراً صحيحاً بين 13 و110.';
                          } else {
                            _ageInlineWarning = null;
                          }
                          if (n != null && n >= 13 && n <= 99) {
                            _age = n;
                            if (n < 18) {
                              _ageVerified18 = false;
                              _radarOptIn = false;
                            }
                          }
                        });
                      },
                    ),
                  ),
                ],
              ),
              if (_ageInlineWarning != null) ...[
                const SizedBox(height: 6),
                Text(
                  _ageInlineWarning!,
                  style: const TextStyle(color: AppTheme.danger, fontSize: 11.5),
                ),
              ],
              Slider(
                value: _age.toDouble().clamp(13, 80),
                min: 13,
                max: 80,
                divisions: 67,
                activeColor: AppTheme.teal,
                label: '$_age سنة',
                onChanged: (v) => _setAge(v.round()),
              ),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  _AgeQuickChip(
                    label: '13-17 مراهقة',
                    selected: _age >= 13 && _age < 18,
                    onTap: () => _setAge(16),
                  ),
                  _AgeQuickChip(
                    label: '18-25 شباب',
                    selected: _age >= 18 && _age <= 25,
                    onTap: () => _setAge(21),
                  ),
                  _AgeQuickChip(
                    label: '26-44 نضج',
                    selected: _age >= 26 && _age <= 44,
                    onTap: () => _setAge(32),
                  ),
                  _AgeQuickChip(
                    label: '45+ حكمة',
                    selected: _age >= 45,
                    onTap: () => _setAge(50),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: (_age < 18 ? AppTheme.amberGlow : AppTheme.teal)
                      .withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: (_age < 18 ? AppTheme.amberGlow : AppTheme.teal)
                        .withValues(alpha: 0.35),
                  ),
                ),
                child: Text(
                  _ageStageDescription(_age, _userGender),
                  style: const TextStyle(fontSize: 11.5, height: 1.4),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'صوت المساعد:',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                  ),
                  TextButton.icon(
                    onPressed: _previewVoice,
                    icon: _previewingVoice
                        ? const VoiceWaveformBadge(active: true)
                        : const Icon(Icons.volume_up_rounded, size: 17),
                    label: Text(
                      _previewingVoice ? 'إيقاف الصوت' : 'جرّب الصوت 🔊',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                ],
              ),
              Row(
                children: [
                  Expanded(
                    child: _SelectablePillCard(
                      label: 'صوت بنت 👩',
                      subtitle: 'دافئ وطبيعي (أم/أخت)',
                      selected: _voiceGender == 'female',
                      accentColor: AppTheme.coral,
                      onTap: () => setState(() => _voiceGender = 'female'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _SelectablePillCard(
                      label: 'صوت ولد 👨',
                      subtitle: 'واثق وودود (أب/أخ)',
                      selected: _voiceGender == 'male',
                      accentColor: AppTheme.violet,
                      onTap: () => setState(() => _voiceGender = 'male'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: const Text(
                  'اختر النبرة المفضلة:',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _CompactChoicePill(
                    label: 'دافئة ورعاية ❤️',
                    selected: _baselineRole == 'warm_companion',
                    accentColor: AppTheme.coral,
                    onTap: () =>
                        setState(() => _baselineRole = 'warm_companion'),
                  ),
                  _CompactChoicePill(
                    label: 'صديق مرح 😄',
                    selected: _baselineRole == 'encouraging_friend',
                    accentColor: AppTheme.teal,
                    onTap: () =>
                        setState(() => _baselineRole = 'encouraging_friend'),
                  ),
                  _CompactChoicePill(
                    label: 'عملي هادئ ✨',
                    selected: _baselineRole == 'calm_organizer',
                    accentColor: AppTheme.violet,
                    onTap: () =>
                        setState(() => _baselineRole = 'calm_organizer'),
                  ),
                  _CompactChoicePill(
                    label: 'وضع العصبي 🔥',
                    selected: _baselineRole == 'roasting_mum',
                    accentColor: AppTheme.amberGlow,
                    onTap: () => setState(() => _baselineRole = 'roasting_mum'),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );

    final optionalSettingsCard = GlassCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      child: ExpansionTile(
        shape: const Border(),
        title: const Text(
          'إعدادات إضافية والخصوصية (اختياري)',
          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
        subtitle: const Text(
          'تفضيلات البريد الإلكتروني، اللغة، ورادار الأصدقاء',
          style: TextStyle(color: AppTheme.mutedText, fontSize: 11),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(2, 0, 2, 12),
        children: [
          TextField(
            controller: _emailController,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(
              labelText: 'بريد Gmail لاستلام التذكيرات (اختياري)',
              hintText: 'name@gmail.com',
            ),
          ),
          const SizedBox(height: 12),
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
          const SizedBox(height: 6),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('موافقة مشاركة الموقع للطوارئ'),
            subtitle: const Text('تُستخدم فقط عند تفعيل زر الاستغاثة'),
            value: _locationConsent,
            onChanged: (v) => setState(() => _locationConsent = v),
          ),
          if (_age >= 18) ...[
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('أؤكد أن عمري 18 عاماً فأكثر'),
              subtitle: const Text(
                'موافقة صريحة منفصلة — تبدأ مغلقة لتأمين رادار الأصدقاء',
              ),
              value: _ageVerified18,
              onChanged: (v) => setState(() {
                _ageVerified18 = v;
                if (!v) _radarOptIn = false;
              }),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('تفعيل رادار الأصدقاء'),
              subtitle: const Text(
                'يتطلب تأكيد عمر 18+ أعلاه؛ يعرض المسافة التقريبية فقط',
              ),
              value: _ageVerified18 && _radarOptIn,
              onChanged: !_ageVerified18
                  ? null
                  : (v) => setState(() => _radarOptIn = v),
            ),
          ] else
            const ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('رادار الأصدقاء'),
              subtitle: Text('مغلق تلقائياً لمن هم أقل من 18 عاماً حمايةً لك'),
            ),
        ],
      ),
    );

    final guardianCard = _age < 18
        ? Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: GlassCard(
              glowColor: AppTheme.amberGlow,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _guardianConsent,
                onChanged: (v) =>
                    setState(() => _guardianConsent = v ?? false),
                title: const Text(
                  'إقرار موافقة ولي الأمر (13 – 17 عاماً)',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                ),
                subtitle: const Text(
                  'أقر بأن لدي موافقة ولي أمري، ومع ذلك يظل الرادار والموقع مغلقين تلقائياً.',
                  style: TextStyle(fontSize: 11, color: AppTheme.mutedText),
                ),
              ),
            ),
          )
        : const SizedBox.shrink();

    final termsCard = GlassCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Column(
        children: [
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _termsAccepted,
            onChanged: (v) => setState(() => _termsAccepted = v ?? false),
            title: const Text(
              'أوافق على شروط الاستخدام وسياسة الخصوصية (السن 13+)',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
            ),
            subtitle: const Text(
              'لا يتم مشاركة موقعك أو ظهورك في الرادار إلا بموافقة إضافية صريحة منك.',
              style: TextStyle(fontSize: 11, color: AppTheme.mutedText),
            ),
          ),
          Wrap(
            spacing: 12,
            alignment: WrapAlignment.center,
            children: [
              TextButton(
                onPressed: () => showPrivacyPolicySheet(
                  context,
                  baseUrl: widget.apiClient.baseUrl,
                ),
                child: const Text('سياسة الخصوصية'),
              ),
              TextButton(
                onPressed: () => showTermsOfServiceSheet(
                  context,
                  baseUrl: widget.apiClient.baseUrl,
                ),
                child: const Text('شروط الاستخدام'),
              ),
              TextButton(
                onPressed: () {
                  showContactSupportDialog(
                    context,
                    apiClient: widget.apiClient,
                    defaultName: _nameController.text.trim(),
                    defaultEmail: _emailController.text.trim(),
                  );
                },
                child: const Text('تواصل معنا'),
              ),
            ],
          ),
        ],
      ),
    );

    final submitSection = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_error != null) ...[
          const SizedBox(height: 10),
          Text(
            _error!,
            style: const TextStyle(color: AppTheme.danger),
          ),
        ],
        const SizedBox(height: 14),
        Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            gradient: const LinearGradient(
              colors: [AppTheme.coral, AppTheme.violet],
            ),
            boxShadow: [
              BoxShadow(
                color: AppTheme.coral.withValues(alpha: 0.35),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: ElevatedButton.icon(
            onPressed: _submitting ? null : _submit,
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.transparent,
              foregroundColor: Colors.white,
              shadowColor: Colors.transparent,
              padding: const EdgeInsets.symmetric(vertical: 15),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            icon: _submitting
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.rocket_launch_rounded),
            label: const Text(
              'ابدأ رحلتك مع Virtual Mum',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
            ),
          ),
        ),
      ],
    );

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: isWide ? 1040 : 640),
              child: SingleChildScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 28),
              child: isWide
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        heroBanner,
                        const SizedBox(height: 16),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              flex: 6,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  identitySetupCard,
                                  submitSection,
                                ],
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              flex: 5,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  googleCard,
                                  const SizedBox(height: 12),
                                  guardianCard,
                                  termsCard,
                                  const SizedBox(height: 12),
                                  optionalSettingsCard,
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        heroBanner,
                        const SizedBox(height: 14),
                        googleCard,
                        const SizedBox(height: 12),
                        identitySetupCard,
                        const SizedBox(height: 12),
                        optionalSettingsCard,
                        const SizedBox(height: 12),
                        guardianCard,
                        termsCard,
                        submitSection,
                      ],
                    ),
            ),
          ),
        ),
      ),
    ),
    );
  }
}

class _SelectablePillCard extends StatelessWidget {
  final String label;
  final String subtitle;
  final bool selected;
  final Color accentColor;
  final VoidCallback onTap;

  const _SelectablePillCard({
    required this.label,
    required this.subtitle,
    required this.selected,
    required this.accentColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          color: selected
              ? accentColor.withValues(alpha: 0.22)
              : AppTheme.cardElevated.withValues(alpha: 0.65),
          border: Border.all(
            color: selected
                ? accentColor
                : Colors.white.withValues(alpha: 0.10),
            width: selected ? 1.6 : 1.0,
          ),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: accentColor.withValues(alpha: 0.24),
                    blurRadius: 12,
                  ),
                ]
              : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 13.5,
                color: selected ? AppTheme.cream : AppTheme.cream.withValues(alpha: 0.88),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: AppTheme.mutedText, fontSize: 10.5),
            ),
          ],
        ),
      ),
    );
  }
}

class _AgeQuickChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _AgeQuickChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return _CompactChoicePill(
      label: label,
      selected: selected,
      accentColor: AppTheme.teal,
      fontSize: 11.5,
      onTap: onTap,
    );
  }
}

class _CompactChoicePill extends StatelessWidget {
  final String label;
  final bool selected;
  final Color accentColor;
  final double fontSize;
  final VoidCallback onTap;

  const _CompactChoicePill({
    required this.label,
    required this.selected,
    required this.accentColor,
    this.fontSize = 12.5,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          color: selected
              ? accentColor.withValues(alpha: 0.28)
              : AppTheme.cardElevated.withValues(alpha: 0.72),
          border: Border.all(
            color: selected
                ? accentColor
                : Colors.white.withValues(alpha: 0.14),
            width: selected ? 1.5 : 1.0,
          ),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: accentColor.withValues(alpha: 0.22),
                    blurRadius: 10,
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (selected) ...[
              Icon(Icons.check_rounded, size: 15, color: accentColor),
              const SizedBox(width: 5),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: fontSize,
                height: 1.35,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: AppTheme.cream,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
