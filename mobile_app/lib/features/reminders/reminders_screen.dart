import 'package:flutter/material.dart';

import '../../core/api/api_client.dart';
import '../../core/models/models.dart';
import '../../core/services/notification_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/google_oauth_helper.dart';

class RemindersScreen extends StatefulWidget {
  final VirtualMumApiClient apiClient;
  final UserProfile user;
  final void Function(UserProfile updated)? onUserUpdated;

  const RemindersScreen({
    super.key,
    required this.apiClient,
    required this.user,
    this.onUserUpdated,
  });

  @override
  State<RemindersScreen> createState() => _RemindersScreenState();
}

class _RemindersScreenState extends State<RemindersScreen> {
  List<ReminderModel> _reminders = [];
  bool _loading = true;
  bool _savingEmail = false;
  bool _testingEmail = false;
  bool _gmailSmtpConfigured = false;
  String? _sendingReminderId;
  String? _followupBanner;
  late TextEditingController _emailCtrl;
  late bool _emailEnabled;

  @override
  void initState() {
    super.initState();
    _emailCtrl = TextEditingController(
      text: widget.user.notificationEmail ?? widget.user.email ?? '',
    );
    _emailEnabled = widget.user.emailNotifications;
    _loadReminders();
    _loadAuthStatus();
  }

  @override
  void dispose() {
    _emailCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadAuthStatus() async {
    try {
      final cfg = await widget.apiClient.getAuthConfig();
      if (mounted) {
        setState(() {
          _gmailSmtpConfigured = (cfg['gmail_smtp_configured'] as bool?) ?? false;
        });
      }
    } catch (_) {}
  }

  Future<void> _loadReminders() async {
    try {
      final list = await widget.apiClient.getReminders(widget.user.id);
      if (mounted) {
        setState(() {
          _reminders = list;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _addReminderDialog() async {
    final titleCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    int minutesFromNow = 30;

    final created = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('إضافة تذكير جديد'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: titleCtrl,
                decoration: const InputDecoration(labelText: 'عنوان المهمة'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: notesCtrl,
                decoration: const InputDecoration(labelText: 'ملاحظات (اختياري)'),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<int>(
                initialValue: minutesFromNow,
                decoration: const InputDecoration(labelText: 'الموعد'),
                items: const [
                  DropdownMenuItem(value: 1, child: Text('بعد دقيقة (للتجربة)')),
                  DropdownMenuItem(value: 15, child: Text('بعد 15 دقيقة')),
                  DropdownMenuItem(value: 30, child: Text('بعد 30 دقيقة')),
                  DropdownMenuItem(value: 60, child: Text('بعد ساعة')),
                  DropdownMenuItem(value: 1440, child: Text('غدًا في نفس الوقت')),
                ],
                onChanged: (v) {
                  if (v != null) setDialogState(() => minutesFromNow = v);
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );

    if (created == true && titleCtrl.text.trim().isNotEmpty) {
      final dueAt = DateTime.now().add(Duration(minutes: minutesFromNow));
      final res = await widget.apiClient.createReminderWithStatus(
        userId: widget.user.id,
        title: titleCtrl.text.trim(),
        dueAtIso: dueAt.toIso8601String(),
        notes: notesCtrl.text.trim().isEmpty ? null : notesCtrl.text.trim(),
      );
      final rem = ReminderModel.fromJson(
        Map<String, dynamic>.from(res['reminder'] as Map),
      );
      await NotificationService.instance.scheduleReminder(
        reminderId: rem.id,
        title: rem.title,
        dueAt: dueAt,
        notes: rem.notes,
      );
      final emailInfo = res['email_notification'] as Map<String, dynamic>?;
      if (mounted && emailInfo != null) {
        final msg = emailInfo['sent'] == true
            ? 'تم حفظ التذكير وإرسال إشعار لـ Gmail ✅'
            : _emailFailureMessage(emailInfo['reason']?.toString());
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
      }
      await _loadReminders();
    }
  }

  String _emailFailureMessage(String? reason) {
    if (reason == 'gmail_not_configured') {
      return 'إرسال Gmail يحتاج إضافة GMAIL_SENDER_EMAIL و GMAIL_APP_PASSWORD في Vercel.';
    }
    if (reason == 'missing_or_invalid_recipient') {
      return 'يرجى حفظ بريد Gmail صحيح أولاً في بطاقة إشعارات Gmail.';
    }
    return 'تعذر الإرسال عبر Gmail: ${reason ?? "غير معروف"}';
  }

  Future<void> _saveEmailSettings({bool? toggleValue}) async {
    setState(() => _savingEmail = true);
    try {
      final email = _emailCtrl.text.trim();
      final nextEnabled = toggleValue ?? _emailEnabled;
      final updated = await widget.apiClient.updateEmailSettings(
        widget.user.id,
        notificationEmail: email,
        emailNotifications: nextEnabled,
      );
      widget.onUserUpdated?.call(updated);
      if (mounted) {
        setState(() => _emailEnabled = updated.emailNotifications);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم حفظ إعدادات إشعارات Gmail ✅')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذر حفظ البريد: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _savingEmail = false);
    }
  }

  Future<void> _sendTestEmail() async {
    setState(() => _testingEmail = true);
    try {
      final email = _emailCtrl.text.trim();
      if (email.isNotEmpty) {
        final updated = await widget.apiClient.updateEmailSettings(
          widget.user.id,
          notificationEmail: email,
          emailNotifications: _emailEnabled,
        );
        widget.onUserUpdated?.call(updated);
      }
      final res = await widget.apiClient.sendTestEmail(widget.user.id);
      if (mounted) {
        final msg = res['sent'] == true
            ? 'تم إرسال إيميل التجربة إلى ${res['recipient']} ✅'
            : _emailFailureMessage(res['reason']?.toString());
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذر إرسال التجربة: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _testingEmail = false);
    }
  }

  Future<void> _sendReminderEmailNow(ReminderModel rem) async {
    setState(() => _sendingReminderId = rem.id);
    try {
      final res = await widget.apiClient.sendReminderEmail(rem.id);
      final info = Map<String, dynamic>.from(
        (res['email_notification'] as Map?) ?? const {},
      );
      if (mounted) {
        final msg = info['sent'] == true
            ? 'تم إرسال تذكير "${rem.title}" إلى Gmail ✅'
            : _emailFailureMessage(info['reason']?.toString());
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
      }
      await _loadReminders();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذر الإرسال لـ Gmail: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _sendingReminderId = null);
    }
  }

  Future<void> _handleAction(ReminderModel rem, String action) async {
    final res = await widget.apiClient.reminderAction(
      reminderId: rem.id,
      action: action,
    );
    final followup = res['followup_suggestion'] as String?;
    if (followup != null) {
      await NotificationService.instance.showFriendlyFollowup(
        'Virtual Mum تتابع معك',
        followup,
      );
    }
    if (mounted) {
      setState(() => _followupBanner = followup);
    }
    await _loadReminders();
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: _loadReminders,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Smart Reminders',
                      style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                    ),
                    Text(
                      'اختر Done أو Pass أو Snooze عند كل تذكير',
                      style: TextStyle(color: AppTheme.mutedText, fontSize: 12),
                    ),
                  ],
                ),
              ),
              ElevatedButton.icon(
                onPressed: _addReminderDialog,
                icon: const Icon(Icons.add_alarm_rounded),
                label: const Text('جديد'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.mail_outline_rounded, color: AppTheme.teal),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'إشعارات Gmail وحساب Google',
                          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                        ),
                      ),
                      if (widget.user.googleLinked)
                        Chip(
                          avatar: const Icon(Icons.verified_rounded, size: 16, color: AppTheme.teal),
                          label: Text(widget.user.email ?? 'Google'),
                        )
                      else
                        TextButton.icon(
                          onPressed: () => launchGoogleSignIn(
                            context: context,
                            apiClient: widget.apiClient,
                            linkUserId: widget.user.id,
                            locale: widget.user.locale,
                            baselineRole: widget.user.baselineRole,
                          ),
                          icon: const Icon(Icons.login_rounded, size: 18),
                          label: const Text('ربط بـ Google'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _emailCtrl,
                          keyboardType: TextInputType.emailAddress,
                          decoration: const InputDecoration(
                            labelText: 'بريد Gmail للإشعارات',
                            hintText: 'example@gmail.com',
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: _savingEmail ? null : () => _saveEmailSettings(),
                        child: Text(_savingEmail ? '...' : 'حفظ'),
                      ),
                    ],
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text('إرسال إيميل Gmail تلقائياً عند إضافة تذكير'),
                    subtitle: Text(
                      _gmailSmtpConfigured
                          ? 'خادم إرسال Gmail جاهز ومفعّل ✅'
                          : 'أدخل بريدك واضغط زر الإرسال اليدوي أو فعّل Gmail SMTP في Vercel',
                      style: const TextStyle(fontSize: 11, color: AppTheme.mutedText),
                    ),
                    value: _emailEnabled,
                    onChanged: _savingEmail
                        ? null
                        : (v) => _saveEmailSettings(toggleValue: v),
                  ),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: OutlinedButton.icon(
                      onPressed: _testingEmail ? null : _sendTestEmail,
                      icon: const Icon(Icons.send_rounded, size: 16),
                      label: Text(_testingEmail ? 'جاري الإرسال...' : 'إرسال إيميل تجريبي'),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_followupBanner != null) ...[
            const SizedBox(height: 12),
            Card(
              color: AppTheme.teal.withValues(alpha: 0.14),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    const Icon(Icons.favorite_outline, color: AppTheme.teal),
                    const SizedBox(width: 10),
                    Expanded(child: Text(_followupBanner!)),
                    IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () => setState(() => _followupBanner = null),
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          if (_loading)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: CircularProgressIndicator(),
              ),
            )
          else if (_reminders.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'لا توجد تذكيرات حتى الآن.\nجرب تقول في الشات: "فكرني بكرة الساعة 8 أذاكر" أو اضغط "جديد".',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppTheme.mutedText),
                ),
              ),
            )
          else
            ..._reminders.map(
              (rem) => Card(
                margin: const EdgeInsets.only(bottom: 12),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              rem.title,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                decoration: rem.status == 'done'
                                    ? TextDecoration.lineThrough
                                    : null,
                              ),
                            ),
                          ),
                          _StatusBadge(status: rem.status),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'الموعد: ${rem.dueAt}',
                        style: const TextStyle(
                          color: AppTheme.mutedText,
                          fontSize: 12,
                        ),
                      ),
                      if (rem.notes != null && rem.notes!.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(rem.notes!),
                      ],
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          FilledButton.tonalIcon(
                            onPressed: () => _handleAction(rem, 'done'),
                            icon: const Icon(Icons.check_circle_outline, size: 18),
                            label: const Text('Done'),
                          ),
                          OutlinedButton.icon(
                            onPressed: () => _handleAction(rem, 'pass'),
                            icon: const Icon(Icons.skip_next_rounded, size: 18),
                            label: Text('Pass (${rem.passCount})'),
                          ),
                          OutlinedButton.icon(
                            onPressed: () => _handleAction(rem, 'snooze'),
                            icon: const Icon(Icons.snooze_rounded, size: 18),
                            label: Text('Snooze (${rem.snoozeCount})'),
                          ),
                          OutlinedButton.icon(
                            onPressed: _sendingReminderId == rem.id
                                ? null
                                : () => _sendReminderEmailNow(rem),
                            icon: Icon(
                              rem.emailSentAt != null
                                  ? Icons.mark_email_read_outlined
                                  : Icons.mail_outline_rounded,
                              size: 18,
                            ),
                            label: Text(
                              _sendingReminderId == rem.id
                                  ? 'جاري...'
                                  : rem.emailSentAt != null
                                      ? 'إعادة إرسال لـ Gmail'
                                      : 'أرسل لـ Gmail',
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  final String status;

  const _StatusBadge({required this.status});

  @override
  Widget build(BuildContext context) {
    Color color = AppTheme.mutedText;
    if (status == 'done') color = AppTheme.teal;
    if (status == 'snoozed') color = AppTheme.coral;
    if (status == 'passed') color = Colors.amber;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        status.toUpperCase(),
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
