import 'package:flutter/material.dart';

import '../../core/api/api_client.dart';
import '../../core/models/models.dart';
import '../../core/services/notification_service.dart';
import '../../core/theme/app_theme.dart';

class RemindersScreen extends StatefulWidget {
  final VirtualMumApiClient apiClient;
  final UserProfile user;

  const RemindersScreen({
    super.key,
    required this.apiClient,
    required this.user,
  });

  @override
  State<RemindersScreen> createState() => _RemindersScreenState();
}

class _RemindersScreenState extends State<RemindersScreen> {
  List<ReminderModel> _reminders = [];
  bool _loading = true;
  String? _followupBanner;

  @override
  void initState() {
    super.initState();
    _loadReminders();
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
      final rem = await widget.apiClient.createReminder(
        userId: widget.user.id,
        title: titleCtrl.text.trim(),
        dueAtIso: dueAt.toIso8601String(),
        notes: notesCtrl.text.trim().isEmpty ? null : notesCtrl.text.trim(),
      );
      await NotificationService.instance.scheduleReminder(
        reminderId: rem.id,
        title: rem.title,
        dueAt: dueAt,
        notes: rem.notes,
      );
      await _loadReminders();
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
