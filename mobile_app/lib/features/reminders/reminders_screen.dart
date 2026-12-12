import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api/api_client.dart';
import '../../core/models/models.dart';
import '../../core/services/notification_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/arabic_date.dart';
import '../../core/utils/google_oauth_helper.dart';
import '../../core/utils/push_helper.dart';
import '../../core/utils/voice_helper.dart';

class RemindersScreen extends StatefulWidget {
  final VirtualMumApiClient apiClient;
  final UserProfile user;
  final void Function(UserProfile updated)? onUserUpdated;
  final Listenable? refreshTrigger;

  const RemindersScreen({
    super.key,
    required this.apiClient,
    required this.user,
    this.onUserUpdated,
    this.refreshTrigger,
  });

  @override
  State<RemindersScreen> createState() => _RemindersScreenState();
}

class _RemindersScreenState extends State<RemindersScreen> {
  List<ReminderModel> _reminders = [];
  bool _loading = true;
  bool _savingEmail = false;
  bool _testingEmail = false;
  bool _enablingPush = false;
  bool _testingPush = false;
  bool _pushSubscribed = false;
  bool _gmailSmtpConfigured = false;
  String _cachedVapidKey = '';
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
    widget.refreshTrigger?.addListener(_onExternalRefresh);
    _loadReminders();
    _loadAuthStatus();
  }

  @override
  void didUpdateWidget(covariant RemindersScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshTrigger != widget.refreshTrigger) {
      oldWidget.refreshTrigger?.removeListener(_onExternalRefresh);
      widget.refreshTrigger?.addListener(_onExternalRefresh);
    }
    if (oldWidget.user.notificationEmail != widget.user.notificationEmail ||
        oldWidget.user.email != widget.user.email) {
      _emailCtrl.text = widget.user.notificationEmail ?? widget.user.email ?? '';
    }
    if (oldWidget.user.emailNotifications != widget.user.emailNotifications) {
      _emailEnabled = widget.user.emailNotifications;
    }
  }

  @override
  void dispose() {
    widget.refreshTrigger?.removeListener(_onExternalRefresh);
    _emailCtrl.dispose();
    super.dispose();
  }

  void _onExternalRefresh() {
    _loadReminders();
  }

  Future<void> _loadAuthStatus() async {
    try {
      final cfg = await widget.apiClient.getAuthConfig();
      final pushSt = kIsWeb ? await getBrowserPushStatus() : const {};
      var key = _cachedVapidKey;
      if (kIsWeb && key.isEmpty) {
        try {
          key = await widget.apiClient.getVapidPublicKey();
        } catch (_) {}
      }
      if (mounted) {
        setState(() {
          _gmailSmtpConfigured = (cfg['gmail_smtp_configured'] as bool?) ?? false;
          _cachedVapidKey = key;
          if (kIsWeb && pushSt['subscribed'] == true) {
            _pushSubscribed = true;
          }
        });
      }
      if (kIsWeb &&
          pushSt['permission'] == 'granted' &&
          key.isNotEmpty) {
        final subRes = await subscribeBrowserWebPush(key);
        if (subRes['ok'] == true && subRes['endpoint'] != null) {
          await widget.apiClient.subscribeWebPush(
            userId: widget.user.id,
            endpoint: subRes['endpoint'] as String,
            p256dh: subRes['p256dh'] as String,
            auth: subRes['auth'] as String,
            userAgent: subRes['userAgent'] as String?,
          );
          if (mounted) setState(() => _pushSubscribed = true);
        }
      }
    } catch (_) {}
  }

  Future<void> _exportAllCalendarIcs() async {
    try {
      final ics = await widget.apiClient.exportRemindersIcsRaw(widget.user.id);
      final downloaded = downloadJsonFile('virtual_mum_reminders.ics', ics);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              downloaded
                  ? 'تم تحميل ملف تقويم Google/Apple (.ics) بنجاح 🗓️'
                  : 'تم تجهيز ملف التقويم (.ics) بنجاح 🗓️',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذر تصدير ملف التقويم: $e')),
        );
      }
    }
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
        dueAtIso: formatLocalIsoWithOffset(dueAt),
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

  String _pushPermissionFeedback(String reason) {
    switch (reason) {
      case 'denied':
        return 'إذن الإشعارات مرفوض في المتصفح (أو وضع التصفح الخفي). افتح إعدادات الموقع بجانب الرابط واجعل الإشعارات "سماح" ثم اضغط هنا.';
      case 'default':
        return 'لم يتم قبول إذن الإشعارات بعد — اضغط "سماح / Allow" عند ظهور نافذة المتصفح.';
      case 'ios_homescreen':
        return 'على iPhone/iPad: اضغط مشاركة ثم "إضافة للشاشة الرئيسية" وافتح التطبيق لتفعيل الإشعارات.';
      default:
        return 'تعذر تفعيل Web Push ($reason).';
    }
  }

  Future<void> _enableWebPush() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      // Request notification permission immediately inside click gesture BEFORE async HTTP/setState
      final perm = await requestBrowserNotificationPermission();
      if (perm != 'granted') {
        if (mounted) {
          messenger.showSnackBar(
            SnackBar(content: Text(_pushPermissionFeedback(perm))),
          );
        }
        return;
      }
      if (mounted) setState(() => _enablingPush = true);
      final vapidKey = _cachedVapidKey.isNotEmpty
          ? _cachedVapidKey
          : await widget.apiClient.getVapidPublicKey();
      if (vapidKey.isNotEmpty) _cachedVapidKey = vapidKey;
      final subRes = await subscribeBrowserWebPush(vapidKey);
      if (subRes['ok'] == true && subRes['endpoint'] != null) {
        await widget.apiClient.subscribeWebPush(
          userId: widget.user.id,
          endpoint: subRes['endpoint'] as String,
          p256dh: subRes['p256dh'] as String,
          auth: subRes['auth'] as String,
          userAgent: subRes['userAgent'] as String?,
        );
        if (mounted) {
          setState(() => _pushSubscribed = true);
          messenger.showSnackBar(
            const SnackBar(content: Text('تم تفعيل إشعارات المتصفح الحقيقية بنجاح 🔔✅')),
          );
        }
      } else if (mounted) {
        final reason = subRes['reason']?.toString() ?? 'unknown';
        messenger.showSnackBar(
          SnackBar(content: Text(_pushPermissionFeedback(reason))),
        );
      }
    } catch (e) {
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(content: Text('تعذر تفعيل Web Push: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _enablingPush = false);
    }
  }

  Future<void> _sendTestPush() async {
    setState(() => _testingPush = true);
    try {
      final res = await widget.apiClient.sendTestPush(widget.user.id);
      final count = (res['sent_count'] as int?) ?? 0;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              count > 0
                  ? 'تم إرسال إشعار متصفح حي ($count جهاز) 🔔'
                  : 'اضغط "تفعيل إشعارات المتصفح" أولاً على هذا الجهاز.',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذر اختبار الإشعار: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _testingPush = false);
    }
  }

  Future<void> _openFocusTimer(ReminderModel rem) async {
    final completed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => _FocusTimerDialog(title: rem.title),
    );
    if (completed == true) {
      await _handleAction(rem, 'done');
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
    try {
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
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذر تنفيذ الإجراء: $e')),
        );
      }
    }
  }

  Widget _buildReminderCard(ReminderModel rem) {
    return RepaintBoundary(
      child: Card(
        margin: const EdgeInsets.only(bottom: 10),
        child: Padding(
          padding: const EdgeInsets.all(14),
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
                'الموعد: ${formatArabicDueDate(rem.dueAt)}',
                style: const TextStyle(
                  color: AppTheme.mutedText,
                  fontSize: 12.5,
                ),
              ),
              if (rem.notes != null && rem.notes!.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(rem.notes!),
              ],
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.tonalIcon(
                    onPressed: () => _handleAction(rem, 'done'),
                    icon: const Icon(Icons.check_circle_outline, size: 18),
                    label: const Text('تمت ✅'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _handleAction(rem, 'pass'),
                    icon: const Icon(Icons.skip_next_rounded, size: 18),
                    label: Text('تخطي (${rem.passCount})'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _handleAction(rem, 'snooze'),
                    icon: const Icon(Icons.snooze_rounded, size: 18),
                    label: Text('تأجيل (${rem.snoozeCount})'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => launchUrl(
                      buildGoogleCalendarEventUri(
                        title: rem.title,
                        dueAtIso: rem.dueAt,
                        notes: rem.notes,
                      ),
                      mode: LaunchMode.externalApplication,
                    ),
                    icon: const Icon(
                      Icons.event_available_rounded,
                      size: 18,
                      color: AppTheme.teal,
                    ),
                    label: const Text('أضف لتقويم Google'),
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
                              ? 'إعادة إرسال للبريد'
                              : 'إرسال للبريد',
                    ),
                  ),
                  if (rem.status != 'done')
                    OutlinedButton.icon(
                      onPressed: () => _openFocusTimer(rem),
                      icon: const Icon(
                        Icons.timer_outlined,
                        size: 18,
                        color: AppTheme.coral,
                      ),
                      label: Text(
                        (rem.snoozeCount + rem.passCount >= 2)
                            ? 'ابدأ 10 دقايق 🔥'
                            : 'تركيز 10 دقايق',
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.sizeOf(context).width >= 880;

    return RefreshIndicator(
      onRefresh: _loadReminders,
      child: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.all(16),
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 8,
            children: [
              const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'التذكيرات الذكية',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                  ),
                  Text(
                    'تابع مهامك بين الإنجاز والتخطي والتأجيل ومزامنة التقويم',
                    style: TextStyle(color: AppTheme.mutedText, fontSize: 12),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: _exportAllCalendarIcs,
                    icon: const Icon(Icons.calendar_month_rounded, size: 18),
                    label: const Text('مزامنة التقويم'),
                  ),
                  ElevatedButton.icon(
                    onPressed: _addReminderDialog,
                    icon: const Icon(Icons.add_alarm_rounded),
                    label: const Text('جديد'),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (kIsWeb) ...[
            Card(
              color: _pushSubscribed
                  ? AppTheme.teal.withValues(alpha: 0.10)
                  : AppTheme.coral.withValues(alpha: 0.12),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          _pushSubscribed
                              ? Icons.notifications_active_rounded
                              : Icons.notifications_off_outlined,
                          color: _pushSubscribed ? AppTheme.teal : AppTheme.coral,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _pushSubscribed
                                ? 'إشعارات المتصفح الحقيقية مفعّلة 🔔✅'
                                : 'إشعارات الجهاز غير مفعّلة بعد ⚠️',
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 14,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'فعّل إشعارات المتصفح الفورية ليصلك تنبيه التذكير على هاتفك أو الكمبيوتر حتى عند إغلاق الصفحة.',
                      style: TextStyle(color: AppTheme.mutedText, fontSize: 11.5),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton.icon(
                          onPressed: _enablingPush ? null : _enableWebPush,
                          icon: const Icon(Icons.notifications_rounded, size: 18),
                          label: Text(
                            _enablingPush
                                ? 'جاري التفعيل...'
                                : _pushSubscribed
                                    ? 'تحديث اشتراك الإشعارات'
                                    : 'تفعيل الإشعارات الآن 🔔',
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: _testingPush ? null : _sendTestPush,
                          icon: const Icon(Icons.bolt_rounded, size: 18),
                          label: Text(_testingPush ? 'جاري...' : 'إشعار تجريبي'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],
          Card(
            child: ExpansionTile(
              shape: const Border(),
              leading: const Icon(Icons.mail_outline_rounded, color: AppTheme.teal),
              title: const Text(
                'إشعارات البريد الإلكتروني وحساب Google',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
              ),
              subtitle: Text(
                widget.user.googleLinked
                    ? (widget.user.email ?? 'مربوط بحساب Google')
                    : 'اضغط لضبط إشعارات البريد الإلكتروني',
                style: const TextStyle(fontSize: 11, color: AppTheme.mutedText),
              ),
              childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              children: [
                if (!widget.user.googleLinked)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton.icon(
                      onPressed: () => launchGoogleSignIn(
                        context: context,
                        apiClient: widget.apiClient,
                        linkUserId: widget.user.id,
                        locale: widget.user.locale,
                        baselineRole: widget.user.baselineRole,
                        termsAccepted: widget.user.termsAcceptedAt != null,
                      ),
                      icon: const Icon(Icons.login_rounded, size: 18),
                      label: const Text('ربط بحساب Google'),
                    ),
                  ),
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
                  title: const Text('إرسال إيميل تلقائياً عند إضافة تذكير'),
                  subtitle: Text(
                    _gmailSmtpConfigured
                        ? 'خادم الإرسال البريدي جاهز ومفعّل ✅'
                        : 'أدخل بريدك واضغط زر الإرسال اليدوي أو فعّل SMTP في الخادم',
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
          if (_followupBanner != null) ...[
            const SizedBox(height: 10),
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
          if (_loading && _reminders.isEmpty)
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
          else if (isWide)
            LayoutBuilder(
              builder: (ctx, box) {
                final itemW = (box.maxWidth - 12) / 2;
                return Wrap(
                  spacing: 12,
                  runSpacing: 2,
                  children: _reminders
                      .map((r) => SizedBox(width: itemW, child: _buildReminderCard(r)))
                      .toList(),
                );
              },
            )
          else
            ..._reminders.map(_buildReminderCard),
        ],
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  final String status;

  const _StatusBadge({required this.status});

  String _arStatus(String st) {
    switch (st) {
      case 'done':
        return 'منجز ✅';
      case 'snoozed':
        return 'مؤجل ⏰';
      case 'passed':
        return 'متخطى';
      default:
        return 'قيد الانتظار';
    }
  }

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
        _arStatus(status),
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _FocusTimerDialog extends StatefulWidget {
  final String title;

  const _FocusTimerDialog({required this.title});

  @override
  State<_FocusTimerDialog> createState() => _FocusTimerDialogState();
}

class _FocusTimerDialogState extends State<_FocusTimerDialog> {
  static const int _initialSeconds = 600;
  int _remainingSeconds = _initialSeconds;
  bool _running = true;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _startTimer();
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || !_running) return;
      if (_remainingSeconds <= 1) {
        _timer?.cancel();
        setState(() {
          _remainingSeconds = 0;
          _running = false;
        });
      } else {
        setState(() => _remainingSeconds -= 1);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mins = (_remainingSeconds ~/ 60).toString().padLeft(2, '0');
    final secs = (_remainingSeconds % 60).toString().padLeft(2, '0');
    return AlertDialog(
      title: Text('وضع التركيز: ${widget.title}'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            '10 دقايق تركيز كاملة — خطوة صغيرة تخلص نص المهمة!',
            style: TextStyle(color: AppTheme.mutedText, fontSize: 12),
          ),
          const SizedBox(height: 16),
          Text(
            '$mins:$secs',
            style: const TextStyle(
              fontSize: 42,
              fontWeight: FontWeight.w800,
              color: AppTheme.teal,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              OutlinedButton.icon(
                onPressed: () => setState(() => _running = !_running),
                icon: Icon(_running ? Icons.pause : Icons.play_arrow),
                label: Text(_running ? 'إيقاف مؤقت' : 'متابعة'),
              ),
              const SizedBox(width: 8),
              TextButton(
                onPressed: () => setState(() {
                  _remainingSeconds = _initialSeconds;
                  _running = true;
                }),
                child: const Text('إعادة 10:00'),
              ),
            ],
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('إغلاق'),
        ),
        FilledButton.icon(
          onPressed: () => Navigator.pop(context, true),
          icon: const Icon(Icons.check_circle_outline),
          label: const Text('أنجزت المهمة ✅'),
        ),
      ],
    );
  }
}
