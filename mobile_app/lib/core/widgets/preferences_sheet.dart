import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../models/models.dart';
import '../theme/app_theme.dart';

const List<(String, String)> kArabicWeekdays = [
  ('sat', 'السبت'),
  ('sun', 'الأحد'),
  ('mon', 'الإثنين'),
  ('tue', 'الثلاثاء'),
  ('wed', 'الأربعاء'),
  ('thu', 'الخميس'),
  ('fri', 'الجمعة'),
];

String formatWorkDaysAr(List<String>? days) {
  if (days == null || days.isEmpty) return 'غير محدد';
  final map = {for (final d in kArabicWeekdays) d.$1: d.$2};
  return days.map((d) => map[d] ?? d).join('، ');
}

/// Shared User Preferences control panel used in BOTH «تخصيص المساعد» and «معلوماتي».
/// Every preference supports independent editing and deletion/reset.
class PreferencesControlSection extends StatefulWidget {
  final VirtualMumApiClient apiClient;
  final UserProfile user;
  final ValueChanged<UserProfile>? onUserUpdated;
  final bool compact;

  const PreferencesControlSection({
    super.key,
    required this.apiClient,
    required this.user,
    this.onUserUpdated,
    this.compact = false,
  });

  @override
  State<PreferencesControlSection> createState() =>
      _PreferencesControlSectionState();
}

class _PreferencesControlSectionState extends State<PreferencesControlSection> {
  late UserProfile _currentUser;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _currentUser = widget.user;
  }

  @override
  void didUpdateWidget(covariant PreferencesControlSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.user != widget.user) {
      _currentUser = widget.user;
    }
  }

  Future<void> _patch({
    String? userGender,
    String? voiceGender,
    String? responseLengthPref,
    bool? allowNicknames,
    String? preferredFocusWindows,
    bool clearFocusWindows = false,
    bool? proactiveFollowupEnabled,
    int? followupDailyLimit,
    String? quietHoursStart,
    String? quietHoursEnd,
    bool clearQuietHours = false,
    List<String>? workDays,
    bool clearWorkDays = false,
    bool? weeklyReviewEnabled,
    String? successMsg,
  }) async {
    setState(() => _saving = true);
    try {
      final updated = await widget.apiClient.updateUserPreferences(
        _currentUser.id,
        userGender: userGender,
        voiceGender: voiceGender,
        responseLengthPref: responseLengthPref,
        allowNicknames: allowNicknames,
        preferredFocusWindows: preferredFocusWindows,
        clearFocusWindows: clearFocusWindows,
        proactiveFollowupEnabled: proactiveFollowupEnabled,
        followupDailyLimit: followupDailyLimit,
        quietHoursStart: quietHoursStart,
        quietHoursEnd: quietHoursEnd,
        clearQuietHours: clearQuietHours,
        workDays: workDays,
        clearWorkDays: clearWorkDays,
        weeklyReviewEnabled: weeklyReviewEnabled,
      );
      if (mounted) {
        setState(() => _currentUser = updated);
        widget.onUserUpdated?.call(updated);
        if (successMsg != null) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(successMsg)));
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyUiError(e, fallback: 'تعذر حفظ التفضيل.'))),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _editFocusWindows() async {
    final ctrl =
        TextEditingController(text: _currentUser.preferredFocusWindows ?? '18:00 - 21:00');
    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('أوقات التركيز المفضلة'),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(
            hintText: 'مثال: 18:00 - 21:00 أو الصبح بدري',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
    if (saved != null && saved.isNotEmpty) {
      await _patch(
        preferredFocusWindows: saved,
        successMsg: 'تم حفظ أوقات التركيز المفضلة ✅',
      );
    }
  }

  Future<void> _editQuietHours() async {
    TimeOfDay start = _parseTime(_currentUser.quietHoursStart, 23, 0);
    TimeOfDay end = _parseTime(_currentUser.quietHoursEnd, 7, 0);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('تحديد أوقات الهدوء'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'لن يتم اقتراح متابعات استباقية خلال هذه الفترة.',
                style: TextStyle(fontSize: 12, color: AppTheme.mutedText),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () async {
                        final p = await showTimePicker(
                          context: ctx,
                          initialTime: start,
                        );
                        if (p != null) setD(() => start = p);
                      },
                      child: Text('من ${_fmt24(start)}'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () async {
                        final p = await showTimePicker(
                          context: ctx,
                          initialTime: end,
                        );
                        if (p != null) setD(() => end = p);
                      },
                      child: Text('إلى ${_fmt24(end)}'),
                    ),
                  ),
                ],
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
    if (ok == true) {
      await _patch(
        quietHoursStart: _fmt24(start),
        quietHoursEnd: _fmt24(end),
        successMsg: 'تم حفظ أوقات الهدوء ✅',
      );
    }
  }

  Future<void> _editWorkDays() async {
    final selected = <String>{...?_currentUser.workDays};
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('تحديد أيام الشغل / الدراسة'),
          content: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: kArabicWeekdays.map((entry) {
              final isOn = selected.contains(entry.$1);
              return FilterChip(
                label: Text(entry.$2),
                selected: isOn,
                onSelected: (v) => setD(() {
                  if (v) {
                    selected.add(entry.$1);
                  } else {
                    selected.remove(entry.$1);
                  }
                }),
              );
            }).toList(),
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
    if (ok == true) {
      if (selected.isEmpty) {
        await _patch(clearWorkDays: true, successMsg: 'تم مسح أيام الشغل.');
      } else {
        await _patch(
          workDays: selected.toList(),
          successMsg: 'تم حفظ أيام الشغل ✅',
        );
      }
    }
  }

  static TimeOfDay _parseTime(String? raw, int defH, int defM) {
    if (raw == null || !raw.contains(':')) {
      return TimeOfDay(hour: defH, minute: defM);
    }
    final parts = raw.split(':');
    return TimeOfDay(
      hour: (int.tryParse(parts[0]) ?? defH).clamp(0, 23),
      minute: (int.tryParse(parts[1]) ?? defM).clamp(0, 59),
    );
  }

  static String _fmt24(TimeOfDay t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final p = AppTheme.of(context);
    final u = _currentUser;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_saving)
          LinearProgressIndicator(minHeight: 2, color: p.teal),
        const SizedBox(height: 6),
        Row(
          children: [
            const Expanded(
              child: Text(
                'طريقة مخاطبتك (مستقلة تمامًا عن صوت المساعد):',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
              ),
            ),
            if (u.userGender != 'unspecified')
              TextButton(
                onPressed: _saving
                    ? null
                    : () => _patch(
                          userGender: 'unspecified',
                          successMsg: 'تم إرجاع المخاطبة للوضع المحايد.',
                        ),
                child: const Text('حذف', style: TextStyle(fontSize: 11.5)),
              ),
          ],
        ),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            ChoiceChip(
              label: const Text('مذكر'),
              selected: u.userGender == 'male',
              onSelected: _saving ? null : (_) => _patch(userGender: 'male'),
            ),
            ChoiceChip(
              label: const Text('مؤنث'),
              selected: u.userGender == 'female',
              onSelected: _saving ? null : (_) => _patch(userGender: 'female'),
            ),
            ChoiceChip(
              label: const Text('محايدة / غير محدد'),
              selected: u.userGender == 'unspecified',
              onSelected:
                  _saving ? null : (_) => _patch(userGender: 'unspecified'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            const Expanded(
              child: Text(
                'طول الرد المفضل:',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
              ),
            ),
            if (u.responseLengthPref != 'concise')
              TextButton(
                onPressed: _saving
                    ? null
                    : () => _patch(
                          responseLengthPref: 'concise',
                          successMsg: 'تم إرجاع طول الرد للافتراضي (مختصر).',
                        ),
                child: const Text('إرجاع للافتراضي',
                    style: TextStyle(fontSize: 11.5)),
              ),
          ],
        ),
        Wrap(
          spacing: 8,
          children: [
            ChoiceChip(
              label: const Text('مختصر'),
              selected: u.responseLengthPref == 'concise',
              onSelected: _saving
                  ? null
                  : (_) => _patch(responseLengthPref: 'concise'),
            ),
            ChoiceChip(
              label: const Text('متوازن'),
              selected: u.responseLengthPref == 'balanced',
              onSelected: _saving
                  ? null
                  : (_) => _patch(responseLengthPref: 'balanced'),
            ),
            ChoiceChip(
              label: const Text('مفصل'),
              selected: u.responseLengthPref == 'detailed',
              onSelected: _saving
                  ? null
                  : (_) => _patch(responseLengthPref: 'detailed'),
            ),
          ],
        ),
        const SizedBox(height: 6),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: u.allowNicknames,
          onChanged:
              _saving ? null : (v) => _patch(allowNicknames: v),
          title: const Text(
            'السماح بالألقاب التشجيعية (مثل «يا بطل»)',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
          ),
          subtitle: Text(
            'عند إغلاقه يستخدم المساعد اسمك فقط بشكل مباشر.',
            style: TextStyle(fontSize: 11, color: p.textMuted),
          ),
        ),
        Divider(color: p.borderSubtle, height: 14),
        // Preferred Focus Windows (edit + delete)
        _PrefTile(
          icon: Icons.timer_outlined,
          title: 'أوقات التركيز المفضلة',
          valueText: u.preferredFocusWindows ?? 'غير محددة',
          hasValue: u.preferredFocusWindows != null,
          onEdit: _saving ? null : _editFocusWindows,
          onDelete: _saving
              ? null
              : () => _patch(
                    clearFocusWindows: true,
                    successMsg: 'تم حذف أوقات التركيز.',
                  ),
        ),
        // Quiet Hours (edit + delete)
        _PrefTile(
          icon: Icons.nightlight_outlined,
          title: 'أوقات الهدوء',
          valueText: (u.quietHoursStart != null && u.quietHoursEnd != null)
              ? 'من ${u.quietHoursStart} إلى ${u.quietHoursEnd}'
              : 'غير محددة',
          hasValue: u.quietHoursStart != null && u.quietHoursEnd != null,
          onEdit: _saving ? null : _editQuietHours,
          onDelete: _saving
              ? null
              : () => _patch(
                    clearQuietHours: true,
                    successMsg: 'تم حذف أوقات الهدوء.',
                  ),
        ),
        // Work Days (edit + delete)
        _PrefTile(
          icon: Icons.calendar_today_outlined,
          title: 'أيام الشغل / الدراسة',
          valueText: formatWorkDaysAr(u.workDays),
          hasValue: u.workDays != null && u.workDays!.isNotEmpty,
          onEdit: _saving ? null : _editWorkDays,
          onDelete: _saving
              ? null
              : () => _patch(
                    clearWorkDays: true,
                    successMsg: 'تم حذف أيام الشغل.',
                  ),
        ),
        Divider(color: p.borderSubtle, height: 14),
        // Proactive follow-up toggle + daily limit
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: u.proactiveFollowupEnabled,
          onChanged: _saving
              ? null
              : (v) => _patch(proactiveFollowupEnabled: v),
          title: const Text(
            'تفعيل المتابعة الاستباقية اللطيفة',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
          ),
          subtitle: Text(
            'اقتراح تصغير المهام المؤجلة مع احترام الحد اليومي وأوقات الهدوء (لا تنبيهات عند عدم الرد).',
            style: TextStyle(fontSize: 11, color: p.textMuted),
          ),
        ),
        if (u.proactiveFollowupEnabled)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Wrap(
              spacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'الحد اليومي للمتابعة:',
                  style: TextStyle(fontSize: 12, color: p.textMuted),
                ),
                for (final lim in [1, 2, 3, 5])
                  ChoiceChip(
                    visualDensity: VisualDensity.compact,
                    label: Text('$lim / يوم'),
                    selected: u.followupDailyLimit == lim,
                    onSelected: _saving
                        ? null
                        : (_) => _patch(followupDailyLimit: lim),
                  ),
              ],
            ),
          ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: u.weeklyReviewEnabled,
          onChanged:
              _saving ? null : (v) => _patch(weeklyReviewEnabled: v),
          title: const Text(
            'المراجعة الأسبوعية في «يومي»',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
          ),
          subtitle: Text(
            'ملخص اختياري يعتمد على الأرقام المسجلة فقط بدون مقارنة أو لوم.',
            style: TextStyle(fontSize: 11, color: p.textMuted),
          ),
        ),
      ],
    );
  }
}

class _PrefTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String valueText;
  final bool hasValue;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  const _PrefTile({
    required this.icon,
    required this.title,
    required this.valueText,
    required this.hasValue,
    this.onEdit,
    this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final p = AppTheme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(icon, size: 17, color: p.teal),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary),
                ),
                Text(
                  valueText,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: hasValue ? p.textPrimary : p.textMuted,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'تعديل',
            visualDensity: VisualDensity.compact,
            onPressed: onEdit,
            icon: const Icon(Icons.edit_outlined, size: 17),
          ),
          if (hasValue)
            IconButton(
              tooltip: 'حذف التفضيل',
              visualDensity: VisualDensity.compact,
              onPressed: onDelete,
              icon: Icon(Icons.delete_outline,
                  size: 17, color: p.danger),
            ),
        ],
      ),
    );
  }
}
