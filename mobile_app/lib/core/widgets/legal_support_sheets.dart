import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/api_client.dart';
import '../theme/app_theme.dart';
import 'cosmic_backdrop.dart';

/// Opens a scrollable modal sheet displaying Virtual Mum's Privacy Policy.
Future<void> showPrivacyPolicySheet(
  BuildContext context, {
  String? baseUrl,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppTheme.of(context).surfaceElevated,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => _LegalSheetContent(
      title: 'سياسة الخصوصية',
      icon: Icons.privacy_tip_outlined,
      accent: AppTheme.of(ctx).teal,
      webPath: '/privacy',
      baseUrl: baseUrl,
      sections: const [
        _LegalSection(
          heading: '1. بيانات الحساب والتخصيص',
          body:
              'نجمع فقط الاسم المفضل، العمر (13 عاماً فأكثر)، والنوع (اختياري) لتخصيص أسلوب المحادثة، بالإضافة إلى بريدك الإلكتروني عند تسجيل الدخول بـ Google أو تفعيل التنبيهات.',
        ),
        _LegalSection(
          heading: '2. الذاكرة الشخصية والوضع المتخفي',
          body:
              'تُستخدم الذاكرة فقط لتحسين استمرارية المساعدة. يمكنك تفعيل الوضع المتخفي من أعلى المحادثة في أي لحظة لمنع حفظ المحادثة أو إضافة ذكريات، كما يمكنك حذف أي ذكرى أو كل الذاكرة بضغطة واحدة.',
        ),
        _LegalSection(
          heading: '3. الموقع ورادار الأصدقاء (اختياريان 100%)',
          body:
              'الموقع والرادار مغلقان افتراضياً. لا يُطلب الموقع إلا بموافقتك لزر الطوارئ (SOS) أو رادار الأصدقاء. رادار الأصدقاء مقتصر على البالغين 18+، يعرض مسافة تقريبية فقط، ويُخفى تلقائياً ليلاً (11م – 6ص) مع وجود الحظر والإبلاغ الفوري.',
        ),
        _LegalSection(
          heading: '4. حماية القُصّر (أقل من 18 عاماً)',
          body:
              'لا يُسمح بالتسجيل لمن هم دون 13 عاماً. الأعمار من 13 إلى 17 عاماً تتطلب إقرار موافقة ولي الأمر وتُغلق عنهم تلقائياً ميزات رادار الأصدقاء ومشاركة الموقع.',
        ),
        _LegalSection(
          heading: '5. تصدير وحذف الحساب بالكامل',
          body:
              'لك كامل الحق في تحميل جميع بياناتك بصيغة JSON أو حذف حسابك نهائياً من تبويب الأمان والخصوصية.',
        ),
      ],
    ),
  );
}

/// Opens a scrollable modal sheet displaying Virtual Mum's Terms of Service.
Future<void> showTermsOfServiceSheet(
  BuildContext context, {
  String? baseUrl,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppTheme.of(context).surfaceElevated,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => _LegalSheetContent(
      title: 'شروط الاستخدام',
      icon: Icons.gavel_rounded,
      accent: AppTheme.of(ctx).coral,
      webPath: '/terms',
      baseUrl: baseUrl,
      sections: const [
        _LegalSection(
          heading: '1. الأهلية والحد الأدنى للسن',
          body:
              'الحد الأدنى لاستخدام Virtual Mum هو 13 عاماً. المستخدمون بين 13 و17 عاماً يلزمهم موافقة ولي الأمر، وميزة رادار الأصدقاء متاحة فقط للبالغين 18+.',
        ),
        _LegalSection(
          heading: '2. إخلاء المسؤولية الطبية والطارئة',
          body:
              'تطبيق Virtual Mum مساعد ذكي للإنتاجية والدعم العام، ولا يُقدم تشخيصاً طبياً أو علاجاً نفسياً، ولا يُعد بديلاً عن الأطباء المختصين أو أرقام الطوارئ الرسمية في بلدك.',
        ),
        _LegalSection(
          heading: '3. قواعد الاستخدام الآمن',
          body:
              'يُمنع استخدام الرادار أو الرسائل أو الصوت في أي مضايقة، تتبع، تحرش، أو محتوى مسيء. تلتزم بحفظ أمان الحساب والإبلاغ عن أي إساءة.',
        ),
      ],
    ),
  );
}

/// Opens an interactive Contact / Support / Report dialog wired to /contact.
Future<void> showContactSupportDialog(
  BuildContext context, {
  required VirtualMumApiClient apiClient,
  String? userId,
  String? defaultName,
  String? defaultEmail,
}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => _ContactSupportDialog(
      apiClient: apiClient,
      userId: userId,
      defaultName: defaultName,
      defaultEmail: defaultEmail,
    ),
  );
}

class _LegalSection {
  final String heading;
  final String body;
  const _LegalSection({required this.heading, required this.body});
}

class _LegalSheetContent extends StatelessWidget {
  final String title;
  final IconData icon;
  final Color accent;
  final String webPath;
  final String? baseUrl;
  final List<_LegalSection> sections;

  const _LegalSheetContent({
    required this.title,
    required this.icon,
    required this.accent,
    required this.webPath,
    this.baseUrl,
    required this.sections,
  });

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: DraggableScrollableSheet(
        initialChildSize: 0.78,
        maxChildSize: 0.94,
        minChildSize: 0.45,
        expand: false,
        builder: (context, scrollCtrl) {
          return Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 44,
                height: 4,
                decoration: BoxDecoration(
                  color: AppTheme.of(context).borderStrong,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 8),
                child: Row(
                  children: [
                    Icon(icon, color: accent),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        title,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  controller: scrollCtrl,
                  padding: const EdgeInsets.fromLTRB(18, 4, 18, 22),
                  children: [
                    ...sections.map(
                      (s) => Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: GlassCard(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                s.heading,
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 14,
                                  color: accent,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                s.body,
                                style: const TextStyle(fontSize: 13, height: 1.5),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (baseUrl != null && baseUrl!.isNotEmpty)
                      TextButton.icon(
                        onPressed: () {
                          final cleanBase = baseUrl!.endsWith('/')
                              ? baseUrl!.substring(0, baseUrl!.length - 1)
                              : baseUrl!;
                          launchUrl(
                            Uri.parse('$cleanBase$webPath'),
                            mode: LaunchMode.externalApplication,
                          );
                        },
                        icon: const Icon(Icons.open_in_new_rounded, size: 17),
                        label: const Text('فتح النسخة الكاملة على الويب'),
                      ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _ContactSupportDialog extends StatefulWidget {
  final VirtualMumApiClient apiClient;
  final String? userId;
  final String? defaultName;
  final String? defaultEmail;

  const _ContactSupportDialog({
    required this.apiClient,
    this.userId,
    this.defaultName,
    this.defaultEmail,
  });

  @override
  State<_ContactSupportDialog> createState() => _ContactSupportDialogState();
}

class _ContactSupportDialogState extends State<_ContactSupportDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _emailCtrl;
  final _msgCtrl = TextEditingController();
  String _category = 'support';
  bool _sending = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.defaultName ?? '');
    _emailCtrl = TextEditingController(text: widget.defaultEmail ?? '');
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _msgCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _nameCtrl.text.trim();
    final msg = _msgCtrl.text.trim();
    if (name.isEmpty || msg.length < 5) {
      setState(() => _error = 'يرجى كتابة اسمك ورسالة لا تقل عن 5 أحرف');
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await widget.apiClient.submitContactMessage(
        userId: widget.userId,
        name: name,
        email: _emailCtrl.text.trim().isEmpty ? null : _emailCtrl.text.trim(),
        category: _category,
        message: msg,
      );
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم إرسال رسالتك لفريق الدعم بنجاح ❤️')),
        );
      }
    } catch (e) {
      if (mounted) setState(() => _error = friendlyUiError(e, fallback: 'تعذر الإرسال، حاول مرة أخرى.'));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.support_agent_rounded, color: AppTheme.teal),
          SizedBox(width: 8),
          Text('تواصل معنا والدعم'),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _nameCtrl,
              decoration: const InputDecoration(labelText: 'الاسم', isDense: true),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _emailCtrl,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(
                labelText: 'البريد للرد (اختياري)',
                isDense: true,
              ),
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              initialValue: _category,
              decoration: const InputDecoration(labelText: 'نوع الرسالة', isDense: true),
              items: const [
                DropdownMenuItem(value: 'support', child: Text('دعم فني / استفسار')),
                DropdownMenuItem(value: 'privacy', child: Text('طلب خصوصية / بيانات')),
                DropdownMenuItem(value: 'abuse_report', child: Text('إبلاغ عن إساءة')),
                DropdownMenuItem(value: 'feedback', child: Text('اقتراح وتحسين')),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _category = v);
              },
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _msgCtrl,
              minLines: 3,
              maxLines: 5,
              decoration: const InputDecoration(
                labelText: 'تفاصيل رسالتك',
                hintText: 'اكتب استفسارك أو المشكلة...',
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: const TextStyle(color: AppTheme.danger, fontSize: 12)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _sending ? null : () => Navigator.pop(context),
          child: const Text('إلغاء'),
        ),
        FilledButton.icon(
          onPressed: _sending ? null : _submit,
          icon: const Icon(Icons.send_rounded, size: 16),
          label: Text(_sending ? 'جارٍ الإرسال...' : 'إرسال'),
        ),
      ],
    );
  }
}
