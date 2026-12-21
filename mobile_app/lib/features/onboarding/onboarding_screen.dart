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
      setState(() => _error = friendlyUiError(e, fallback: 'تعذر الاتصال بالخادم، حاول مرة أخرى.'));
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = AppTheme.of(context);
    final isWide = MediaQuery.sizeOf(context).width >= 880;

    final heroBanner = GlassCard(
      glowColor: _baselineRole == 'roasting_mum'
          ? p.amberGlow
          : p.primary,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: p.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  'Virtual Mum • AI Companion',
                  textDirection: TextDirection.ltr,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: p.primary,
                  ),
                ),
              ),
              const ThemeToggleButton(),
            ],
          ),
          const SizedBox(height: 12),
          AiCompanionOrb(
            size: 76,
            showSpeechDots: true,
            roastingMode: _baselineRole == 'roasting_mum',
          ),
          const SizedBox(height: 12),
          Text(
            'Virtual Mum',
            style: TextStyle(
              fontSize: 27,
              fontWeight: FontWeight.w900,
              color: p.textPrimary,
              letterSpacing: 0.2,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'تطبيق لا يكتفي بتذكيرك بما عليك فعله، بل يتذكرك أنت أيضًا',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: p.textMuted,
              fontSize: 13,
              height: 1.4,
            ),
          ),
        ],
      ),
    );

    final identitySetupCard = GlassCard(
      glowColor: p.teal,
      padding: const EdgeInsets.all(18),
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
          const SizedBox(height: 14),
          const Text(
            'طريقة المخاطبة المفضلة:',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _SelectablePillCard(
                  label: 'ولد 👨',
                  subtitle: 'مخاطبة مذكرة',
                  selected: _userGender == 'male',
                  accentColor: p.primary,
                  onTap: () => setState(() => _userGender = 'male'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _SelectablePillCard(
                  label: 'بنت 👩',
                  subtitle: 'مخاطبة مؤنثة',
                  selected: _userGender == 'female',
                  accentColor: p.primary,
                  onTap: () => setState(() => _userGender = 'female'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'السن:',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                    ),
                    Text(
                      'لتقديم تجربة مناسبة وآمنة لعمرك (13+)',
                      style: TextStyle(color: p.textMuted, fontSize: 11),
                    ),
                  ],
                ),
              ),
              SizedBox(
                width: 96,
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
              style: TextStyle(color: p.danger, fontSize: 11.5),
            ),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _AgeQuickChip(
                label: '13-17',
                selected: _age >= 13 && _age < 18,
                onTap: () => _setAge(16),
              ),
              _AgeQuickChip(
                label: '18-25',
                selected: _age >= 18 && _age <= 25,
                onTap: () => _setAge(21),
              ),
              _AgeQuickChip(
                label: '26-44',
                selected: _age >= 26 && _age <= 44,
                onTap: () => _setAge(32),
              ),
              _AgeQuickChip(
                label: '45+',
                selected: _age >= 45,
                onTap: () => _setAge(50),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            _ageStageDescription(_age, _userGender),
            style: TextStyle(
              color: _age < 18 ? p.amberGlow : p.textMuted,
              fontSize: 11.5,
              height: 1.35,
            ),
          ),
        ],
      ),
    );

    final optionalSettingsCard = GlassCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        shape: const Border(),
        title: const Text(
          'خصّص تجربتك — اختياري',
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
        ),
        subtitle: Text(
          'الصوت (${_voiceGender == "male" ? "ولد" : "بنت"})، النبرة، البريد، اللغة، والرادار',
          style: TextStyle(color: p.textMuted, fontSize: 11.5),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(2, 4, 2, 12),
        children: [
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
                  subtitle: 'دافئ وطبيعي',
                  selected: _voiceGender == 'female',
                  accentColor: p.primary,
                  onTap: () => setState(() => _voiceGender = 'female'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _SelectablePillCard(
                  label: 'صوت ولد 👨',
                  subtitle: 'واثق وودود',
                  selected: _voiceGender == 'male',
                  accentColor: p.primary,
                  onTap: () => setState(() => _voiceGender = 'male'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          const Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text(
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
                accentColor: p.primary,
                onTap: () => setState(() => _baselineRole = 'warm_companion'),
              ),
              _CompactChoicePill(
                label: 'صديق مرح 😄',
                selected: _baselineRole == 'encouraging_friend',
                accentColor: p.primary,
                onTap: () =>
                    setState(() => _baselineRole = 'encouraging_friend'),
              ),
              _CompactChoicePill(
                label: 'عملي هادئ ✨',
                selected: _baselineRole == 'calm_organizer',
                accentColor: p.primary,
                onTap: () => setState(() => _baselineRole = 'calm_organizer'),
              ),
              _CompactChoicePill(
                label: 'وضع العصبي 🔥',
                selected: _baselineRole == 'roasting_mum',
                accentColor: p.amberGlow,
                onTap: () => setState(() => _baselineRole = 'roasting_mum'),
              ),
            ],
          ),
          const SizedBox(height: 14),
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
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'لغة التواصل المفضلة',
            ),
            items: const [
              DropdownMenuItem(
                value: 'ar_eg',
                child: Text(
                  'العربية (لهجة مصرية / ودودة)',
                  overflow: TextOverflow.ellipsis,
                ),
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
              glowColor: p.amberGlow,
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
                subtitle: Text(
                  'أقر بأن لدي موافقة ولي أمري، ومع ذلك يظل الرادار والموقع مغلقين تلقائياً.',
                  style: TextStyle(fontSize: 11, color: p.textMuted),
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
            subtitle: Text(
              'لا يتم مشاركة موقعك أو ظهورك في الرادار إلا بموافقة إضافية صريحة منك.',
              style: TextStyle(fontSize: 11, color: p.textMuted),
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
            style: TextStyle(color: p.danger),
          ),
        ],
        const SizedBox(height: 14),
          Semantics(
            button: true,
            label: 'ابدأ المحادثة — الدخول إلى شاشة الشات',
            child: ElevatedButton.icon(
              onPressed: _submitting ? null : _submit,
              style: ElevatedButton.styleFrom(
                backgroundColor: p.ctaPill,
                foregroundColor: p.onCtaPill,
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              icon: _submitting
                  ? SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: p.onCtaPill,
                      ),
                    )
                  : const Icon(Icons.chat_bubble_outline_rounded),
              label: const Text(
                'ابدأ المحادثة',
                style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
              ),
            ),
          ),
      ],
    );

    final googleCard = GlassCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OutlinedButton.icon(
            onPressed: _googleLoading ? null : _signInWithGoogle,
            style: OutlinedButton.styleFrom(
              foregroundColor: p.textPrimary,
              side: BorderSide(color: p.borderStrong),
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(999),
              ),
            ),
            icon: _googleLoading
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.g_mobiledata_rounded, size: 24),
            label: const Text(
              'الدخول بحساب Google',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'لحفظ محادثاتك وتذكيراتك على أجهزتك',
            textAlign: TextAlign.center,
            style: TextStyle(color: p.textMuted, fontSize: 11.5),
          ),
        ],
      ),
    );

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: isWide ? 600 : 560),
              child: SingleChildScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 28),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    heroBanner,
                    const SizedBox(height: 14),
                    identitySetupCard,
                    const SizedBox(height: 12),
                    optionalSettingsCard,
                    const SizedBox(height: 12),
                    guardianCard,
                    termsCard,
                    submitSection,
                    const SizedBox(height: 14),
                    googleCard,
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
    final p = AppTheme.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          color: selected
              ? accentColor.withValues(alpha: p.isDark ? 0.22 : 0.12)
              : p.surfaceElevated.withValues(alpha: p.isDark ? 0.65 : 0.90),
          border: Border.all(
            color: selected
                ? accentColor
                : p.borderSubtle,
            width: selected ? 1.6 : 1.0,
          ),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: accentColor.withValues(alpha: 0.18),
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
                color: p.textPrimary,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: p.textMuted, fontSize: 10.5),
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
    final p = AppTheme.of(context);
    return _CompactChoicePill(
      label: label,
      selected: selected,
      accentColor: p.primary,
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
    final p = AppTheme.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          color: selected
              ? accentColor.withValues(alpha: p.isDark ? 0.28 : 0.14)
              : p.surfaceElevated.withValues(alpha: p.isDark ? 0.72 : 0.90),
          border: Border.all(
            color: selected
                ? accentColor
                : p.borderSubtle,
            width: selected ? 1.5 : 1.0,
          ),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: accentColor.withValues(alpha: 0.18),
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
                color: p.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
