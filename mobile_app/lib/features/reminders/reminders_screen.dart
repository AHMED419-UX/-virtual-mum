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
import '../../core/widgets/focus_start_sheet.dart';
import '../../core/widgets/preferences_sheet.dart';
import '../../core/widgets/task_breakdown_sheet.dart';

class RemindersScreen extends StatefulWidget {
  final VirtualMumApiClient apiClient;
  final UserProfile user;
  final void Function(UserProfile updated)? onUserUpdated;
  final Listenable? refreshTrigger;
  final FocusSessionController? focusController;
  final bool notificationsEnabled;
  final Future<bool> Function()? onEnableNotificationsRequested;

  const RemindersScreen({
    super.key,
    required this.apiClient,
    required this.user,
    this.onUserUpdated,
    this.refreshTrigger,
    this.focusController,
    this.notificationsEnabled = false,
    this.onEnableNotificationsRequested,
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
  int _remLoadGen = 0;
  late TextEditingController _emailCtrl;
  late bool _emailEnabled;
  FocusSessionController? _ownedFocus;

  FocusSessionController get _effectiveFocus =>
      widget.focusController ??
      (_ownedFocus ??= FocusSessionController(
        apiClient: widget.apiClient,
        userId: widget.user.id,
      ));

  bool get _notifChannelReady =>
      _pushSubscribed ||
      widget.notificationsEnabled ||
      (widget.user.emailNotifications &&
          ((widget.user.notificationEmail ?? widget.user.email ?? '')
              .trim()
              .isNotEmpty));

  String _dashboardBucket = 'all';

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
    _ownedFocus?.dispose();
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
          SnackBar(content: Text(friendlyUiError(e, fallback: 'تعذر تصدير ملف التقويم.'))),
        );
      }
    }
  }

  Future<void> _loadReminders() async {
    final gen = ++_remLoadGen;
    try {
      final list = await widget.apiClient.getReminders(widget.user.id);
      if (mounted && gen == _remLoadGen) {
        setState(() {
          _reminders = list;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted && gen == _remLoadGen) setState(() => _loading = false);
    }
  }

  Future<void> _addReminderDialog() async {
    final titleCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    int minutesFromNow = 30;
    bool isRecurring = false;
    String freq = 'daily'; // daily | weekly | workdays
    final selectedDays = <String>{...?widget.user.workDays};
    TimeOfDay pickedTime = const TimeOfDay(hour: 19, minute: 0);
    final reqId = 'rem-${DateTime.now().microsecondsSinceEpoch}';

    String previewRuleAr() {
      final hh = pickedTime.hour;
      final mm = pickedTime.minute.toString().padLeft(2, '0');
      final p = hh >= 12 ? 'م' : 'ص';
      final h12 = (hh % 12 == 0) ? 12 : (hh % 12);
      final timeStr = '$h12:$mm $p';
      if (freq == 'daily') return 'كل يوم الساعة $timeStr';
      final dayMap = {for (final d in kArabicWeekdays) d.$1: d.$2};
      final daysList = selectedDays.map((d) => dayMap[d] ?? d).toList();
      final daysStr = daysList.isEmpty ? 'اختر الأيام أولاً' : daysList.join(' و');
      if (freq == 'workdays') return 'أيام الشغل ($daysStr) الساعة $timeStr';
      return 'كل $daysStr الساعة $timeStr';
    }

    final created = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('إضافة تذكير جديد'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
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
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: isRecurring,
                  onChanged: (v) => setDialogState(() => isRecurring = v),
                  title: const Text('تذكير متكرر 🔁',
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
                ),
                if (!isRecurring)
                  DropdownButtonFormField<int>(
                    initialValue: minutesFromNow,
                    isExpanded: true,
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
                  )
                else ...[
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      ChoiceChip(
                        label: const Text('كل يوم'),
                        selected: freq == 'daily',
                        onSelected: (_) => setDialogState(() => freq = 'daily'),
                      ),
                      ChoiceChip(
                        label: const Text('أيام محددة'),
                        selected: freq == 'weekly',
                        onSelected: (_) => setDialogState(() => freq = 'weekly'),
                      ),
                      ChoiceChip(
                        label: const Text('أيام الشغل'),
                        selected: freq == 'workdays',
                        onSelected: (_) => setDialogState(() => freq = 'workdays'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (freq == 'weekly' || freq == 'workdays') ...[
                    Text(
                      freq == 'workdays' && (widget.user.workDays == null || widget.user.workDays!.isEmpty)
                          ? 'حدد أيام الشغل الخاصة بك (غير محفوظة بعد):'
                          : 'الأيام:',
                      style: const TextStyle(fontSize: 11.5, color: AppTheme.mutedText),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: kArabicWeekdays.map((d) {
                        final on = selectedDays.contains(d.$1);
                        return FilterChip(
                          visualDensity: VisualDensity.compact,
                          label: Text(d.$2, style: const TextStyle(fontSize: 11.5)),
                          selected: on,
                          onSelected: (v) => setDialogState(() {
                            if (v) {
                              selectedDays.add(d.$1);
                            } else {
                              selectedDays.remove(d.$1);
                            }
                          }),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 8),
                  ],
                  OutlinedButton.icon(
                    onPressed: () async {
                      final p = await showTimePicker(
                        context: ctx,
                        initialTime: pickedTime,
                      );
                      if (p != null) setDialogState(() => pickedTime = p);
                    },
                    icon: const Icon(Icons.access_time_rounded, size: 17),
                    label: Text(
                      'الساعة: ${pickedTime.hour.toString().padLeft(2, '0')}:${pickedTime.minute.toString().padLeft(2, '0')}',
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppTheme.teal.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppTheme.teal.withValues(alpha: 0.35)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'معاينة القاعدة: ${previewRuleAr()}',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.teal,
                          ),
                        ),
                        const SizedBox(height: 3),
                        const Text(
                          'تنتج الحلقة التالية بعد إتمام الحالية؛ جدولة الخلفية التلقائية تعتمد على تفعيل الإشعارات ودورة الخادم اليومية.',
                          style: TextStyle(fontSize: 10.5, color: AppTheme.mutedText),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              onPressed: (isRecurring && freq != 'daily' && selectedDays.isEmpty)
                  ? null
                  : () => Navigator.pop(ctx, true),
              child: Text(isRecurring ? 'تأكيد وحفظ التكرار' : 'حفظ'),
            ),
          ],
        ),
      ),
    );

    if (created == true && titleCtrl.text.trim().isNotEmpty) {
      try {
        if (isRecurring) {
          if (freq == 'workdays' &&
              selectedDays.isNotEmpty &&
              (widget.user.workDays == null || widget.user.workDays!.isEmpty)) {
            try {
              final upd = await widget.apiClient.updateUserPreferences(
                widget.user.id,
                workDays: selectedDays.toList(),
              );
              widget.onUserUpdated?.call(upd);
            } catch (_) {}
          }
          final hhmm =
              '${pickedTime.hour.toString().padLeft(2, '0')}:${pickedTime.minute.toString().padLeft(2, '0')}';
          final res = await widget.apiClient.createRecurringReminder(
            userId: widget.user.id,
            title: titleCtrl.text.trim(),
            freq: freq,
            days: freq == 'daily' ? null : selectedDays.toList(),
            timeHhmm: hhmm,
            notes: notesCtrl.text.trim().isEmpty ? null : notesCtrl.text.trim(),
            timezoneOffsetMinutes: DateTime.now().timeZoneOffset.inMinutes,
            clientRequestId: reqId,
          );
          final rem = ReminderModel.fromJson(
            Map<String, dynamic>.from(res['reminder'] as Map),
          );
          final dt = DateTime.tryParse(rem.dueAt);
          if (dt != null) {
            await NotificationService.instance.scheduleReminder(
              reminderId: rem.id,
              title: rem.title,
              dueAt: dt,
              notes: rem.notes,
            );
          }
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  'تم حفظ التذكير المتكرر (${res['recurrence_description'] ?? ''}) ✅',
                ),
              ),
            );
          }
          await _loadReminders();
          return;
        }

        final dueAt = DateTime.now().add(Duration(minutes: minutesFromNow));
        final res = await widget.apiClient.createReminderWithStatus(
          userId: widget.user.id,
          title: titleCtrl.text.trim(),
          dueAtIso: formatLocalIsoWithOffset(dueAt),
          notes: notesCtrl.text.trim().isEmpty ? null : notesCtrl.text.trim(),
          clientRequestId: reqId,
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
        } else if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('تم حفظ التذكير بنجاح ✅')),
          );
        }
        await _loadReminders();
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(friendlyUiError(e, fallback: 'تعذر حفظ التذكير، حاول مرة أخرى.'))),
          );
        }
      }
    }
  }

  Future<void> _toggleSeriesPause(ReminderModel rem) async {
    final nextPaused = !rem.recurrencePaused;
    try {
      await widget.apiClient.manageRecurringSeries(
        reminderId: rem.id,
        scope: 'all_future',
        paused: nextPaused,
      );
      await _loadReminders();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              nextPaused
                  ? 'تم إيقاف السلسلة المتكررة مؤقتًا ⏸'
                  : 'تم استئناف السلسلة المتكررة ▶️',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyUiError(e, fallback: 'تعذر تحديث حالة السلسلة.'))),
        );
      }
    }
  }

  Future<void> _editSeriesScopeDialog(ReminderModel rem, String scope) async {
    final titleCtrl = TextEditingController(text: rem.title);
    final notesCtrl = TextEditingController(text: rem.notes ?? '');
    TimeOfDay pickedTime = TimeOfDay.fromDateTime(
      DateTime.tryParse(rem.dueAt)?.toLocal() ?? DateTime.now(),
    );
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(
            scope == 'this_only'
                ? 'تعديل هذه المرة فقط'
                : 'تعديل السلسلة كلها',
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: titleCtrl,
                decoration: const InputDecoration(labelText: 'عنوان المهمة'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: notesCtrl,
                decoration: const InputDecoration(labelText: 'ملاحظات'),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () async {
                  final p = await showTimePicker(
                    context: ctx,
                    initialTime: pickedTime,
                  );
                  if (p != null) setD(() => pickedTime = p);
                },
                icon: const Icon(Icons.access_time_rounded, size: 17),
                label: Text(
                  'الساعة: ${pickedTime.hour.toString().padLeft(2, '0')}:${pickedTime.minute.toString().padLeft(2, '0')}',
                ),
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
              child: const Text('حفظ التعديل'),
            ),
          ],
        ),
      ),
    );
    if (ok == true) {
      try {
        final origLocal = DateTime.tryParse(rem.dueAt)?.toLocal() ?? DateTime.now();
        final nextDt = DateTime(
          origLocal.year,
          origLocal.month,
          origLocal.day,
          pickedTime.hour,
          pickedTime.minute,
        );
        final hhmm =
            '${pickedTime.hour.toString().padLeft(2, '0')}:${pickedTime.minute.toString().padLeft(2, '0')}';
        await widget.apiClient.manageRecurringSeries(
          reminderId: rem.id,
          scope: scope,
          title: titleCtrl.text.trim(),
          notes: notesCtrl.text.trim(),
          dueAtIso: formatLocalIsoWithOffset(nextDt),
          timeHhmm: scope == 'all_future' ? hhmm : null,
        );
        await _loadReminders();
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(friendlyUiError(e, fallback: 'تعذر تعديل التذكير.'))),
          );
        }
      }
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
          SnackBar(content: Text(friendlyUiError(e, fallback: 'تعذر حفظ البريد.'))),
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
          SnackBar(content: Text(friendlyUiError(e, fallback: 'تعذر إرسال التجربة.'))),
        );
      }
    } finally {
      if (mounted) setState(() => _testingEmail = false);
    }
  }

  String _pushPermissionFeedback(String reason, {bool localReady = false}) =>
      pushErrorFeedback(reason, localReady: localReady);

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
        final localReady = (subRes['permission']?.toString() ?? perm) == 'granted';
        messenger.showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 7),
            content: Text(_pushPermissionFeedback(reason, localReady: localReady)),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(content: Text(friendlyUiError(e, fallback: 'تعذر تفعيل إشعارات المتصفح.'))),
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
          SnackBar(content: Text(friendlyUiError(e, fallback: 'تعذر اختبار الإشعار.'))),
        );
      }
    } finally {
      if (mounted) setState(() => _testingPush = false);
    }
  }

  Future<void> _openFocusTimer(ReminderModel rem) async {
    await showFocusSessionSheet(
      context: context,
      focusController: _effectiveFocus,
      apiClient: widget.apiClient,
      userId: widget.user.id,
      initialTaskTitle: rem.title,
      sourceType: 'reminder',
      sourceId: rem.id,
      taskSteps: rem.steps,
      initialMinutes: 10,
      notificationsEnabled: _notifChannelReady,
      onEnableNotificationsRequested: widget.onEnableNotificationsRequested,
    );
  }

  Future<void> _openBreakdownForReminder(ReminderModel rem) async {
    await showTaskBreakdownEditor(
      context: context,
      apiClient: widget.apiClient,
      userId: widget.user.id,
      taskTitle: rem.title,
      sourceType: 'reminder',
      sourceId: rem.id,
      initialSteps: rem.steps,
      onApprove: (approved) async {
        await widget.apiClient.saveReminderSteps(
          reminderId: rem.id,
          steps: approved,
        );
        await _loadReminders();
      },
    );
  }

  Future<void> _toggleReminderStep(
    ReminderModel rem,
    int idx,
    bool nextDone,
  ) async {
    if (idx < 0 || idx >= rem.steps.length) return;
    final nextSteps = [
      for (int i = 0; i < rem.steps.length; i++)
        i == idx ? rem.steps[i].copyWith(isDone: nextDone) : rem.steps[i],
    ];
    await widget.apiClient.saveReminderSteps(
      reminderId: rem.id,
      steps: nextSteps,
    );
    await _loadReminders();
    final allDone = nextSteps.isNotEmpty && nextSteps.every((s) => s.isDone);
    if (allDone && rem.status != 'done' && mounted) {
      final confirmDone = await askCompleteParentTaskAfterAllSteps(
        context,
        rem.title,
      );
      if (confirmDone && mounted) {
        await _handleAction(rem, 'done');
      }
    }
  }

  Future<void> _openHelpStartForReminder(ReminderModel rem) async {
    await showHelpMeStartSheet(
      context: context,
      apiClient: widget.apiClient,
      userId: widget.user.id,
      focusController: _effectiveFocus,
      initialTaskTitle: rem.title,
      sourceType: 'reminder',
      sourceId: rem.id,
      notificationsEnabled: _notifChannelReady,
      onEnableNotificationsRequested: widget.onEnableNotificationsRequested,
    );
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
          SnackBar(content: Text(friendlyUiError(e, fallback: 'تعذر الإرسال إلى البريد.'))),
        );
      }
    } finally {
      if (mounted) setState(() => _sendingReminderId = null);
    }
  }

  Future<void> _handleAction(
    ReminderModel rem,
    String action, {
    int snoozeMinutes = 15,
    String? customDueAtIso,
  }) async {
    try {
      final res = await widget.apiClient.reminderAction(
        reminderId: rem.id,
        action: action,
        snoozeMinutes: snoozeMinutes,
        customDueAtIso: customDueAtIso,
        notificationsReady: _notifChannelReady,
      );
      final updatedMap = res['reminder'] as Map<String, dynamic>?;
      if (updatedMap != null && action == 'snooze') {
        final updatedRem = ReminderModel.fromJson(updatedMap);
        final dt = DateTime.tryParse(updatedRem.dueAt);
        if (dt != null) {
          await NotificationService.instance.scheduleReminder(
            reminderId: updatedRem.id,
            title: updatedRem.title,
            dueAt: dt,
            notes: updatedRem.notes,
          );
        }
      } else if (action == 'done') {
        await NotificationService.instance.cancelReminder(rem.id);
        final nextMap = res['next_occurrence'] as Map<String, dynamic>?;
        if (nextMap != null) {
          final nextRem = ReminderModel.fromJson(nextMap);
          final dt = DateTime.tryParse(nextRem.dueAt);
          if (dt != null) {
            await NotificationService.instance.scheduleReminder(
              reminderId: nextRem.id,
              title: nextRem.title,
              dueAt: dt,
              notes: nextRem.notes,
            );
          }
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  'تمت ✅ وتمت جدولة الحلقة القادمة: ${formatReminderCardTime(nextRem.dueAt)}',
                ),
              ),
            );
          }
        }
      }

      final followup = res['followup_suggestion'] as String?;
      final notifNote = res['notification_note'] as String?;
      if (mounted) {
        setState(() => _followupBanner = followup);
        if (notifNote != null && action == 'snooze') {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(notifNote)),
          );
        }
      }
      await _loadReminders();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyUiError(e, fallback: 'تعذر تنفيذ الإجراء.'))),
        );
      }
    }
  }

  Future<void> _openSnoozeSheet(ReminderModel rem) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppTheme.of(context).surfaceElevated,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'تأجيل: ${rem.title}',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.of(ctx).textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'التأجيل بيحدّث نفس التذكير بدون إنشاء نسخة مكررة.',
                style: TextStyle(fontSize: 12, color: AppTheme.of(ctx).textMuted),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ActionChip(
                    label: const Text('+10 دقايق'),
                    onPressed: () {
                      Navigator.pop(ctx);
                      _handleAction(rem, 'snooze', snoozeMinutes: 10);
                    },
                  ),
                  ActionChip(
                    label: const Text('+30 دقيقة'),
                    onPressed: () {
                      Navigator.pop(ctx);
                      _handleAction(rem, 'snooze', snoozeMinutes: 30);
                    },
                  ),
                  ActionChip(
                    label: const Text('+ساعة'),
                    onPressed: () {
                      Navigator.pop(ctx);
                      _handleAction(rem, 'snooze', snoozeMinutes: 60);
                    },
                  ),
                  ActionChip(
                    label: const Text('بكرة 9 ص'),
                    onPressed: () {
                      Navigator.pop(ctx);
                      final tmr = DateTime.now().add(const Duration(days: 1));
                      final target = DateTime(tmr.year, tmr.month, tmr.day, 9, 0);
                      _handleAction(
                        rem,
                        'snooze',
                        customDueAtIso: formatLocalIsoWithOffset(target),
                      );
                    },
                  ),
                ],
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () async {
                  Navigator.pop(ctx);
                  final now = DateTime.now();
                  final base = DateTime.tryParse(rem.dueAt)?.toLocal() ??
                      now.add(const Duration(minutes: 30));
                  final pickedDate = await showDatePicker(
                    context: context,
                    initialDate: base.isBefore(now) ? now : base,
                    firstDate: now.subtract(const Duration(days: 1)),
                    lastDate: now.add(const Duration(days: 365)),
                  );
                  if (pickedDate == null || !mounted) return;
                  final pickedTime = await showTimePicker(
                    context: context,
                    initialTime: TimeOfDay.fromDateTime(base),
                  );
                  if (pickedTime == null || !mounted) return;
                  final target = DateTime(
                    pickedDate.year,
                    pickedDate.month,
                    pickedDate.day,
                    pickedTime.hour,
                    pickedTime.minute,
                  );
                  await _handleAction(
                    rem,
                    'snooze',
                    customDueAtIso: formatLocalIsoWithOffset(target),
                  );
                },
                icon: const Icon(Icons.event_rounded, size: 18),
                label: const Text('اختار موعد مخصص (تاريخ ووقت)'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _editReminderDialog(ReminderModel rem) async {
    final titleCtrl = TextEditingController(text: rem.title);
    DateTime pickedLocal =
        DateTime.tryParse(rem.dueAt)?.toLocal() ??
            DateTime.now().add(const Duration(minutes: 15));

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          Future<void> pickDate() async {
            final d = await showDatePicker(
              context: ctx,
              initialDate: pickedLocal,
              firstDate: DateTime.now().subtract(const Duration(days: 1)),
              lastDate: DateTime.now().add(const Duration(days: 730)),
            );
            if (d == null) return;
            setDialogState(() {
              pickedLocal = DateTime(
                d.year,
                d.month,
                d.day,
                pickedLocal.hour,
                pickedLocal.minute,
              );
            });
          }

          Future<void> pickTime() async {
            final t = await showTimePicker(
              context: ctx,
              initialTime: TimeOfDay.fromDateTime(pickedLocal),
            );
            if (t == null) return;
            setDialogState(() {
              pickedLocal = DateTime(
                pickedLocal.year,
                pickedLocal.month,
                pickedLocal.day,
                t.hour,
                t.minute,
              );
            });
          }

          return AlertDialog(
            title: const Text('تعديل التذكير'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: titleCtrl,
                    decoration: const InputDecoration(labelText: 'عنوان المهمة'),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      ActionChip(
                        label: const Text('+15 دقيقة'),
                        onPressed: () => setDialogState(
                          () => pickedLocal =
                              DateTime.now().add(const Duration(minutes: 15)),
                        ),
                      ),
                      ActionChip(
                        label: const Text('+ساعة'),
                        onPressed: () => setDialogState(
                          () => pickedLocal =
                              DateTime.now().add(const Duration(hours: 1)),
                        ),
                      ),
                      ActionChip(
                        label: const Text('غداً 9 ص'),
                        onPressed: () => setDialogState(() {
                          final tmr = DateTime.now().add(const Duration(days: 1));
                          pickedLocal = DateTime(tmr.year, tmr.month, tmr.day, 9, 0);
                        }),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: pickDate,
                          icon: const Icon(Icons.calendar_today_rounded, size: 15),
                          label: Text(
                            '${pickedLocal.day}/${pickedLocal.month}/${pickedLocal.year}',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: pickTime,
                          icon: const Icon(Icons.access_time_rounded, size: 15),
                          label: Text(
                            '${pickedLocal.hour.toString().padLeft(2, '0')}:${pickedLocal.minute.toString().padLeft(2, '0')}',
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('إلغاء'),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('حفظ التعديل'),
              ),
            ],
          );
        },
      ),
    );
    final updatedTitle = titleCtrl.text.trim();
    titleCtrl.dispose();
    if (saved != true || !mounted) return;
    try {
      final updated = await widget.apiClient.updateReminder(
        rem.id,
        title: updatedTitle.isEmpty ? rem.title : updatedTitle,
        dueAtIso: formatLocalIsoWithOffset(pickedLocal),
      );
      await NotificationService.instance.scheduleReminder(
        reminderId: updated.id,
        title: updated.title,
        dueAt: pickedLocal,
        notes: updated.notes,
      );
      await _loadReminders();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم تعديل الموعد ✅')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyUiError(e, fallback: 'تعذر تعديل التذكير.'))),
        );
      }
    }
  }

  Future<void> _deleteReminderWithConfirm(ReminderModel rem) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('إلغاء وحذف التذكير'),
        content: Text('هل تريد حذف "${rem.title}" نهائياً؟'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('تراجع'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.danger,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await widget.apiClient.deleteReminder(rem.id);
      await _loadReminders();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم حذف التذكير.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyUiError(e, fallback: 'تعذر حذف التذكير.'))),
        );
      }
    }
  }

  Future<void> _openNotificationSettingsSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppTheme.of(context).surfaceElevated,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        final sp = AppTheme.of(ctx);
        return StatefulBuilder(
          builder: (ctx, setSheetState) => Padding(
            padding: EdgeInsets.fromLTRB(
              18,
              16,
              18,
              18 + MediaQuery.viewInsetsOf(ctx).bottom,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(Icons.notifications_active_outlined, color: sp.teal),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'إعدادات التنبيهات والمزامنة',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: sp.textPrimary,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  if (kIsWeb) ...[
                    const SizedBox(height: 10),
                    Card(
                      color: _pushSubscribed
                          ? sp.teal.withValues(alpha: 0.10)
                          : sp.amberGlow.withValues(alpha: 0.12),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _pushSubscribed
                                  ? 'إشعارات المتصفح مفعّلة 🔔✅'
                                  : 'إشعارات المتصفح غير مفعّلة بعد',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 14,
                                color: sp.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'تصلك التنبيهات في وقتها حتى لو قفلت المتصفح. يمكنك الرفض دون تعطيل باقي التطبيق.',
                              style: TextStyle(
                                color: sp.textMuted,
                                fontSize: 11.5,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                ElevatedButton.icon(
                                  onPressed: _enablingPush
                                      ? null
                                      : () async {
                                          await _enableWebPush();
                                          setSheetState(() {});
                                        },
                                  icon: const Icon(Icons.notifications_rounded,
                                      size: 17),
                                  label: Text(
                                    _enablingPush
                                        ? 'جاري التفعيل...'
                                        : _pushSubscribed
                                            ? 'تحديث اشتراك الإشعارات'
                                            : 'تفعيل الإشعارات',
                                  ),
                                ),
                                OutlinedButton.icon(
                                  onPressed: _testingPush ? null : _sendTestPush,
                                  icon: const Icon(Icons.bolt_rounded, size: 17),
                                  label: Text(
                                    _testingPush ? 'جاري...' : 'إشعار تجريبي',
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Text(
                            'البريد الإلكتروني والتقويم',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 14,
                            ),
                          ),
                          const SizedBox(height: 8),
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
                                  termsAccepted:
                                      widget.user.termsAcceptedAt != null,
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
                              ElevatedButton(
                                onPressed: _savingEmail
                                    ? null
                                    : () async {
                                        await _saveEmailSettings();
                                        setSheetState(() {});
                                      },
                                child: Text(_savingEmail ? '...' : 'حفظ'),
                              ),
                            ],
                          ),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            title: const Text(
                                'إرسال إيميل تلقائياً عند إضافة تذكير'),
                            subtitle: Text(
                              _gmailSmtpConfigured
                                  ? 'خادم الإرسال البريدي جاهز ومفعّل ✅'
                                  : 'أدخل بريدك واضغط زر الإرسال اليدوي',
                              style: const TextStyle(
                                fontSize: 11,
                                color: AppTheme.mutedText,
                              ),
                            ),
                            value: _emailEnabled,
                            onChanged: _savingEmail
                                ? null
                                : (v) async {
                                    await _saveEmailSettings(toggleValue: v);
                                    setSheetState(() {});
                                  },
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              OutlinedButton.icon(
                                onPressed:
                                    _testingEmail ? null : _sendTestEmail,
                                icon: const Icon(Icons.send_rounded, size: 16),
                                label: Text(_testingEmail
                                    ? 'جاري...'
                                    : 'إيميل تجريبي'),
                              ),
                              OutlinedButton.icon(
                                onPressed: _exportAllCalendarIcs,
                                icon: const Icon(Icons.calendar_month_rounded,
                                    size: 16),
                                label: const Text('تصدير للتقويم (.ics)'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildSectionHeader(String title, int count, Color accent) {
    final p = AppTheme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 8),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          Text(
            title,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: p.textPrimary,
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: p.cardElevated,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              '$count',
              style: TextStyle(fontSize: 11.5, color: p.textMuted),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBentoTile({
    required String bucketKey,
    required String label,
    required int count,
    required Color accent,
    required IconData icon,
  }) {
    final p = AppTheme.of(context);
    final selected = _dashboardBucket == bucketKey;
    return InkWell(
      onTap: () => setState(() {
        _dashboardBucket = selected ? 'all' : bucketKey;
      }),
      borderRadius: BorderRadius.circular(18),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: selected ? accent.withValues(alpha: 0.14) : p.cardSurface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: selected ? accent : p.borderSubtle,
            width: selected ? 1.5 : 1.0,
          ),
          boxShadow: [
            BoxShadow(
              color: p.shadowColor,
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: accent, size: 20),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '$count',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                      color: p.textPrimary,
                    ),
                  ),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: p.textMuted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildReminderCard(ReminderModel rem) {
    final p = AppTheme.of(context);
    final isDone = rem.status == 'done';
    return RepaintBoundary(
      child: Card(
        margin: const EdgeInsets.only(bottom: 10),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          rem.title,
                          style: TextStyle(
                            fontSize: 16.5,
                            fontWeight: FontWeight.w800,
                            color: isDone ? p.textMuted : p.textPrimary,
                            decoration:
                                isDone ? TextDecoration.lineThrough : null,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          formatReminderCardTime(rem.dueAt),
                          style: TextStyle(
                            color: isDone ? p.textMuted : p.primary,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (rem.recurrenceDescription != null) ...[
                          const SizedBox(height: 4),
                          Wrap(
                            spacing: 6,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color: (rem.recurrencePaused
                                          ? p.amberGlow
                                          : p.teal)
                                      .withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  rem.recurrencePaused
                                      ? '⏸ متوقف مؤقتًا • ${rem.recurrenceDescription}'
                                      : '🔁 ${rem.recurrenceDescription}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: rem.recurrencePaused
                                        ? p.amberGlow
                                        : p.teal,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (rem.status != 'pending') ...[
                    const SizedBox(width: 8),
                    _StatusBadge(status: rem.status),
                  ],
                ],
              ),
              if (rem.notes != null && rem.notes!.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  rem.notes!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: p.textMuted,
                    fontSize: 12.5,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              if (rem.steps.isNotEmpty) ...[
                TaskStepsChecklistWidget(
                  steps: rem.steps,
                  onToggleStep: isDone
                      ? null
                      : (i, v) => _toggleReminderStep(rem, i, v),
                  onEditSteps: isDone ? null : () => _openBreakdownForReminder(rem),
                ),
                const SizedBox(height: 10),
              ],
              if (!isDone && (rem.snoozeCount + rem.passCount >= 2)) ...[
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: ActionChip(
                    avatar: Icon(Icons.compress_rounded,
                        size: 16, color: p.amberGlow),
                    label: Text(
                      'اتأجل ${rem.snoozeCount + rem.passCount} مرات — نصغّره لـ 5 دقايق؟',
                      style: const TextStyle(fontSize: 11.5),
                    ),
                    onPressed: () => _openHelpStartForReminder(rem),
                  ),
                ),
              ],
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (!isDone) ...[
                    ElevatedButton.icon(
                      onPressed: () => _handleAction(rem, 'done'),
                      style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                      icon: const Icon(Icons.check_rounded, size: 17),
                      label: const Text('تمت'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _openSnoozeSheet(rem),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: p.textPrimary,
                        side: BorderSide(color: p.borderStrong),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                      icon: const Icon(Icons.snooze_rounded, size: 16),
                      label: Text(
                        rem.snoozeCount > 0
                            ? 'تأجيل (${rem.snoozeCount})'
                            : 'تأجيل',
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _openHelpStartForReminder(rem),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: p.primary,
                        side: BorderSide(
                          color: p.primary.withValues(alpha: 0.35),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                      icon: const Icon(Icons.bolt_rounded, size: 16),
                      label: const Text('ساعدني أبدأ'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _openBreakdownForReminder(rem),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: p.textPrimary,
                        side: BorderSide(color: p.borderStrong),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                      icon: const Icon(Icons.splitscreen_rounded, size: 16),
                      label: Text(
                        rem.steps.isNotEmpty ? 'تعديل الخطوات' : 'قسّم المهمة',
                      ),
                    ),
                  ] else
                    Text(
                      'مهمة مكتملة',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: p.teal,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  PopupMenuButton<String>(
                    tooltip: 'المزيد',
                    onSelected: (choice) {
                      if (choice == 'edit') {
                        _editReminderDialog(rem);
                      } else if (choice == 'edit_this_only') {
                        _editSeriesScopeDialog(rem, 'this_only');
                      } else if (choice == 'edit_series_all') {
                        _editSeriesScopeDialog(rem, 'all_future');
                      } else if (choice == 'toggle_series_pause') {
                        _toggleSeriesPause(rem);
                      } else if (choice == 'pass') {
                        _handleAction(rem, 'pass');
                      } else if (choice == 'focus') {
                        _openFocusTimer(rem);
                      } else if (choice == 'gcal') {
                        launchUrl(
                          buildGoogleCalendarEventUri(
                            title: rem.title,
                            dueAtIso: rem.dueAt,
                            notes: rem.notes,
                          ),
                          mode: LaunchMode.externalApplication,
                        );
                      } else if (choice == 'email') {
                        _sendReminderEmailNow(rem);
                      } else if (choice == 'delete') {
                        _deleteReminderWithConfirm(rem);
                      }
                    },
                    itemBuilder: (ctx) => [
                      if (!isDone && rem.recurrenceRule != null) ...[
                        const PopupMenuItem(
                          value: 'edit_this_only',
                          child: ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.looks_one_outlined, size: 18),
                            title: Text('تعديل هذه المرة فقط'),
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'edit_series_all',
                          child: ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.repeat_rounded, size: 18),
                            title: Text('تعديل السلسلة كلها'),
                          ),
                        ),
                        PopupMenuItem(
                          value: 'toggle_series_pause',
                          child: ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(
                              rem.recurrencePaused
                                  ? Icons.play_arrow_rounded
                                  : Icons.pause_circle_outline_rounded,
                              size: 18,
                            ),
                            title: Text(
                              rem.recurrencePaused
                                  ? 'استئناف السلسلة'
                                  : 'إيقاف السلسلة مؤقتًا',
                            ),
                          ),
                        ),
                      ],
                      if (!isDone) ...[
                        const PopupMenuItem(
                          value: 'edit',
                          child: ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.edit_calendar_rounded, size: 18),
                            title: Text('تعديل الموعد'),
                          ),
                        ),
                        PopupMenuItem(
                          value: 'pass',
                          child: ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading:
                                const Icon(Icons.skip_next_rounded, size: 18),
                            title: Text('تخطي (${rem.passCount})'),
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'focus',
                          child: ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.timer_outlined, size: 18),
                            title: Text('ابدأ جلسة تركيز'),
                          ),
                        ),
                      ],
                      const PopupMenuItem(
                        value: 'gcal',
                        child: ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading:
                              Icon(Icons.event_available_rounded, size: 18),
                          title: Text('أضف لتقويم Google'),
                        ),
                      ),
                      PopupMenuItem(
                        enabled: _sendingReminderId != rem.id,
                        value: 'email',
                        child: ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.mail_outline_rounded, size: 18),
                          title: Text(
                            _sendingReminderId == rem.id
                                ? 'جاري الإرسال...'
                                : rem.emailSentAt != null
                                    ? 'إعادة إرسال للبريد'
                                    : 'إرسال للبريد',
                          ),
                        ),
                      ),
                      const PopupMenuDivider(),
                      const PopupMenuItem(
                        value: 'delete',
                        child: ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(
                            Icons.delete_outline_rounded,
                            size: 18,
                            color: AppTheme.danger,
                          ),
                          title: Text(
                            'إلغاء وحذف',
                            style: TextStyle(color: AppTheme.danger),
                          ),
                        ),
                      ),
                    ],
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: p.borderSubtle),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.more_horiz_rounded,
                            size: 16,
                            color: p.textMuted,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            'المزيد',
                            style: TextStyle(
                              fontSize: 12,
                              color: p.textMuted,
                            ),
                          ),
                        ],
                      ),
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

  Widget _buildGroupedReminderGrid(List<ReminderModel> items, bool isWide) {
    if (!isWide) {
      return Column(
        children: items.map(_buildReminderCard).toList(),
      );
    }
    return LayoutBuilder(
      builder: (ctx, box) {
        final itemW = (box.maxWidth - 12) / 2;
        return Wrap(
          spacing: 12,
          runSpacing: 2,
          children: items
              .map((r) => SizedBox(width: itemW, child: _buildReminderCard(r)))
              .toList(),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = AppTheme.of(context);
    final isWide = MediaQuery.sizeOf(context).width >= 880;
    final now = DateTime.now();
    final endOfToday = DateTime(now.year, now.month, now.day, 23, 59, 59);
    final overdueList = <ReminderModel>[];
    final todayList = <ReminderModel>[];
    final upcomingList = <ReminderModel>[];
    final completedList = <ReminderModel>[];

    for (final rem in _reminders) {
      if (rem.status == 'done') {
        completedList.add(rem);
      } else {
        final due = DateTime.tryParse(rem.dueAt)?.toLocal();
        if (due != null && due.isBefore(now)) {
          overdueList.add(rem);
        } else if (due == null || !due.isAfter(endOfToday)) {
          todayList.add(rem);
        } else {
          upcomingList.add(rem);
        }
      }
    }

    final showOverdue = _dashboardBucket == 'all' || _dashboardBucket == 'overdue';
    final showToday = _dashboardBucket == 'all' || _dashboardBucket == 'today';
    final showUpcoming = _dashboardBucket == 'all' || _dashboardBucket == 'upcoming';
    final showCompleted = _dashboardBucket == 'all' || _dashboardBucket == 'done';

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 920),
        child: RefreshIndicator(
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
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'لوحة التذكيرات الذكية',
                        style: TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.w800,
                          color: p.textPrimary,
                        ),
                      ),
                      Text(
                        'مهامك اليومية، المتأخرة، القادمة، والمكتملة في مكان واحد',
                        style: TextStyle(
                          color: p.textMuted,
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: _openNotificationSettingsSheet,
                        icon: const Icon(Icons.notifications_none_rounded,
                            size: 18),
                        label: const Text('إعدادات التنبيهات'),
                      ),
                      ElevatedButton.icon(
                        onPressed: _addReminderDialog,
                        icon: const Icon(Icons.add_alarm_rounded, size: 18),
                        label: const Text('جديد'),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 12),
              LayoutBuilder(
                builder: (ctx, box) {
                  final cols = box.maxWidth >= 680 ? 4 : 2;
                  const gap = 10.0;
                  final tileW = (box.maxWidth - gap * (cols - 1)) / cols;
                  return Wrap(
                    spacing: gap,
                    runSpacing: gap,
                    children: [
                      SizedBox(
                        width: tileW,
                        child: _buildBentoTile(
                          bucketKey: 'overdue',
                          label: 'مهام متأخرة',
                          count: overdueList.length,
                          accent: p.danger,
                          icon: Icons.warning_amber_rounded,
                        ),
                      ),
                      SizedBox(
                        width: tileW,
                        child: _buildBentoTile(
                          bucketKey: 'today',
                          label: 'مهام اليوم',
                          count: todayList.length,
                          accent: p.primary,
                          icon: Icons.today_rounded,
                        ),
                      ),
                      SizedBox(
                        width: tileW,
                        child: _buildBentoTile(
                          bucketKey: 'upcoming',
                          label: 'مهام قادمة',
                          count: upcomingList.length,
                          accent: p.amberGlow,
                          icon: Icons.upcoming_rounded,
                        ),
                      ),
                      SizedBox(
                        width: tileW,
                        child: _buildBentoTile(
                          bucketKey: 'done',
                          label: 'مهام مكتملة',
                          count: completedList.length,
                          accent: p.teal,
                          icon: Icons.task_alt_rounded,
                        ),
                      ),
                    ],
                  );
                },
              ),
              if (_followupBanner != null) ...[
                const SizedBox(height: 12),
                Card(
                  color: p.teal.withValues(alpha: 0.14),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        Icon(Icons.favorite_outline, color: p.teal),
                        const SizedBox(width: 10),
                        Expanded(child: Text(_followupBanner!)),
                        IconButton(
                          icon: const Icon(Icons.close, size: 18),
                          onPressed: () =>
                              setState(() => _followupBanner = null),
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
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      children: [
                        Text(
                          'مفيش تذكيرات دلوقتي.\nتقدر تقول في المحادثة: "فكرني بكرة الساعة 8 أذاكر" أو تضيف مهمة مباشرة.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: p.textMuted, height: 1.5),
                        ),
                        const SizedBox(height: 12),
                        ElevatedButton.icon(
                          onPressed: _addReminderDialog,
                          icon: const Icon(Icons.add_alarm_rounded, size: 18),
                          label: const Text('إضافة أول تذكير'),
                        ),
                      ],
                    ),
                  ),
                )
              else ...[
                if (showOverdue && overdueList.isNotEmpty) ...[
                  _buildSectionHeader('المتأخرة', overdueList.length, p.danger),
                  _buildGroupedReminderGrid(overdueList, isWide),
                ],
                if (showToday && todayList.isNotEmpty) ...[
                  _buildSectionHeader('اليوم', todayList.length, p.primary),
                  _buildGroupedReminderGrid(todayList, isWide),
                ],
                if (showUpcoming && upcomingList.isNotEmpty) ...[
                  _buildSectionHeader(
                      'القادمة', upcomingList.length, p.amberGlow),
                  _buildGroupedReminderGrid(upcomingList, isWide),
                ],
                if (showCompleted && completedList.isNotEmpty) ...[
                  _buildSectionHeader(
                      'المكتملة', completedList.length, p.teal),
                  _buildGroupedReminderGrid(completedList, isWide),
                ],
              ],
            ],
          ),
        ),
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
    final p = AppTheme.of(context);
    Color color = p.textMuted;
    if (status == 'done') color = p.teal;
    if (status == 'snoozed') color = p.coral;
    if (status == 'passed') color = p.amberGlow;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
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
