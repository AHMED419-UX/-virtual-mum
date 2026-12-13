import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../../core/api/api_client.dart';
import '../../core/models/models.dart';
import '../../core/services/notification_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/push_helper.dart';
import '../../core/utils/voice_helper.dart';
import '../../core/widgets/cosmic_backdrop.dart';

class DailyHubScreen extends StatefulWidget {
  final VirtualMumApiClient apiClient;
  final UserProfile user;
  final Listenable? refreshTrigger;
  final VoidCallback? onRemindersUpdated;
  final Future<bool> Function()? onEnableNotificationsRequested;

  const DailyHubScreen({
    super.key,
    required this.apiClient,
    required this.user,
    this.refreshTrigger,
    this.onRemindersUpdated,
    this.onEnableNotificationsRequested,
  });

  @override
  State<DailyHubScreen> createState() => _DailyHubScreenState();
}

class _DraftPlanItem {
  final String? id;
  String category;
  final TextEditingController detailsCtrl;
  String? remindAtTime;
  bool remindEnabled;
  final String? reminderId;
  bool isDone;

  _DraftPlanItem({
    this.id,
    required this.category,
    required String details,
    this.remindAtTime,
    this.remindEnabled = true,
    this.reminderId,
    this.isDone = false,
  }) : detailsCtrl = TextEditingController(text: details);

  void dispose() => detailsCtrl.dispose();
}

class _DailyHubScreenState extends State<DailyHubScreen> {
  DailyBriefModel? _brief;
  WeeklyInsightsModel? _insights;
  List<MoodLogModel> _moods = [];
  List<HabitModel> _habits = [];
  bool _loading = true;

  // Interactive Daily Plan & Azkar state
  late DateTime _selectedPlanDate;
  List<DailyPlanItemModel> _savedPlanItems = [];
  final List<_DraftPlanItem> _draftPlanRows = [];
  List<AzkarItemModel> _azkar = [];
  int _selectedZekrIdx = 0;
  bool _loadingPlan = false;
  bool _savingPlan = false;
  bool _planDirty = false;
  PrayerScheduleModel? _prayerSchedule;
  bool _savingPrayer = false;
  bool _pushGranted = false;

  static const List<String> _presetCategories = [
    'مذاكرة',
    'إنجليزي',
    'تاريخ',
    'عربي',
    'رياضيات',
    'علوم',
    'مشروع / شغل',
    'رياضة',
    'مهام شخصية',
  ];

  String _selectedMood = 'happy';
  int _selectedEnergy = 4;
  final _moodNoteCtrl = TextEditingController();
  final _habitTitleCtrl = TextEditingController();
  bool _savingMood = false;
  bool _addingHabit = false;
  bool _speakingBrief = false;
  bool _loadingBriefVoice = false;
  String? _milestoneBanner;

  static const _moodOptions = [
    ('happy', '😊 سعيد'),
    ('calm', '😌 هادئ'),
    ('stressed', '😤 مضغوط'),
    ('tired', '😴 تعبان'),
    ('sad', '😔 حزين'),
  ];

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _selectedPlanDate = DateTime(now.year, now.month, now.day);
    widget.refreshTrigger?.addListener(_onExternalRefresh);
    _loadAll();
  }

  @override
  void didUpdateWidget(covariant DailyHubScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshTrigger != widget.refreshTrigger) {
      oldWidget.refreshTrigger?.removeListener(_onExternalRefresh);
      widget.refreshTrigger?.addListener(_onExternalRefresh);
    }
  }

  @override
  void dispose() {
    widget.refreshTrigger?.removeListener(_onExternalRefresh);
    stopSpeaking();
    _clearDraftRows();
    _moodNoteCtrl.dispose();
    _habitTitleCtrl.dispose();
    super.dispose();
  }

  void _clearDraftRows() {
    for (final row in _draftPlanRows) {
      row.dispose();
    }
    _draftPlanRows.clear();
  }

  String _formatDateIso(DateTime dt) {
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '${dt.year}-$m-$d';
  }

  static String _arabicWeekday(int weekday) {
    switch (weekday) {
      case DateTime.monday:
        return 'الاتنين';
      case DateTime.tuesday:
        return 'التلات';
      case DateTime.wednesday:
        return 'الأربعاء';
      case DateTime.thursday:
        return 'الخميس';
      case DateTime.friday:
        return 'الجمعة';
      case DateTime.saturday:
        return 'السبت';
      default:
        return 'الأحد';
    }
  }

  static String _arabicMonth(int month) {
    const months = [
      '',
      'يناير',
      'فبراير',
      'مارس',
      'أبريل',
      'مايو',
      'يونيو',
      'يوليو',
      'أغسطس',
      'سبتمبر',
      'أكتوبر',
      'نوفمبر',
      'ديسمبر',
    ];
    return months[month.clamp(1, 12)];
  }

  String _formatTime12h(String? hhmm) {
    if (hhmm == null || hhmm.isEmpty) return 'اضبط الموعد';
    final parts = hhmm.split(':');
    final h = int.tryParse(parts[0]) ?? 20;
    final m = parts.length > 1 ? (int.tryParse(parts[1]) ?? 0) : 0;
    final period = h >= 12 ? 'م' : 'ص';
    final h12 = (h % 12 == 0) ? 12 : (h % 12);
    return '$h12:${m.toString().padLeft(2, '0')} $period';
  }

  String _defaultNextHourTime() {
    final next = DateTime.now().add(const Duration(hours: 1));
    return '${next.hour.toString().padLeft(2, '0')}:00';
  }

  void _rebuildDraftRowsFromSaved() {
    _clearDraftRows();
    for (final item in _savedPlanItems) {
      _draftPlanRows.add(
        _DraftPlanItem(
          id: item.id,
          category: item.category,
          details: item.details,
          remindAtTime: item.remindAtTime ?? _defaultNextHourTime(),
          remindEnabled: item.remindEnabled,
          reminderId: item.reminderId,
          isDone: item.isDone,
        ),
      );
    }
    _planDirty = false;
  }

  void _addBlankPlanRow() {
    setState(() {
      _draftPlanRows.add(
        _DraftPlanItem(
          category: _presetCategories[
              _draftPlanRows.length % _presetCategories.length],
          details: '',
          remindAtTime: _defaultNextHourTime(),
          remindEnabled: true,
        ),
      );
      _planDirty = true;
    });
  }

  Future<void> _pickCustomCategory(_DraftPlanItem row) async {
    final ctrl = TextEditingController(text: row.category);
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('اسم المادة أو التخصص'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'مثال: فيزياء / أحياء / لغة ألمانية',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('تأكيد'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (res != null && res.isNotEmpty && mounted) {
      setState(() {
        row.category = res;
        _planDirty = true;
      });
    }
  }

  Future<void> _pickReminderTime(_DraftPlanItem row) async {
    final parts = (row.remindAtTime ?? _defaultNextHourTime()).split(':');
    final initial = TimeOfDay(
      hour: int.tryParse(parts[0]) ?? 20,
      minute: parts.length > 1 ? (int.tryParse(parts[1]) ?? 0) : 0,
    );
    final picked = await showTimePicker(context: context, initialTime: initial);
    if (picked == null || !mounted) return;
    setState(() {
      row.remindAtTime =
          '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
      row.remindEnabled = true;
      _planDirty = true;
    });
  }

  Future<void> _loadDailyPlanOnly(DateTime targetDate) async {
    if (mounted) setState(() => _loadingPlan = true);
    try {
      final res = await widget.apiClient.getDailyPlan(
        widget.user.id,
        planDate: _formatDateIso(targetDate),
      );
      if (mounted) {
        setState(() {
          _selectedPlanDate = targetDate;
          _savedPlanItems = res.items;
          _azkar = res.azkar;
          _rebuildDraftRowsFromSaved();
          _loadingPlan = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingPlan = false);
    }
  }

  Future<void> _saveDailyPlan() async {
    if (_savingPlan) return;
    final dateStr = _formatDateIso(_selectedPlanDate);
    final payload = <DailyPlanItemModel>[];
    for (int i = 0; i < _draftPlanRows.length; i++) {
      final row = _draftPlanRows[i];
      final txt = row.detailsCtrl.text.trim();
      if (txt.isEmpty) continue;
      payload.add(
        DailyPlanItemModel(
          id: row.id,
          planDate: dateStr,
          category: row.category,
          details: txt,
          remindAtTime: row.remindAtTime ?? _defaultNextHourTime(),
          remindEnabled: row.remindEnabled,
          reminderId: row.reminderId,
          isDone: row.isDone,
          position: i,
        ),
      );
    }

    setState(() => _savingPlan = true);
    try {
      final res = await widget.apiClient.saveDailyPlan(
        userId: widget.user.id,
        planDate: dateStr,
        items: payload,
        timezoneOffsetMinutes: DateTime.now().timeZoneOffset.inMinutes,
      );
      for (final rem in res.syncedReminders) {
        final dt = DateTime.tryParse(rem.dueAt);
        if (dt != null && rem.status != 'done') {
          await NotificationService.instance.scheduleReminder(
            reminderId: rem.id,
            title: rem.title,
            dueAt: dt,
            notes: rem.notes,
          );
        }
      }
      widget.onRemindersUpdated?.call();
      if (mounted) {
        setState(() {
          _savedPlanItems = res.items;
          if (res.azkar.isNotEmpty) _azkar = res.azkar;
          _rebuildDraftRowsFromSaved();
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              res.syncedReminders.isNotEmpty
                  ? 'تم حفظ قائمتك وتفعيل ${res.syncedReminders.length} تذكير في ميعادها ✅🔔'
                  : 'تم حفظ قائمتك بنجاح ✅',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذر حفظ القائمة: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _savingPlan = false);
    }
  }

  Future<void> _toggleDraftDone(_DraftPlanItem row, bool nextVal) async {
    setState(() => row.isDone = nextVal);
    if (row.id != null && !_planDirty) {
      try {
        await widget.apiClient.toggleDailyPlanItemDone(
          userId: widget.user.id,
          itemId: row.id!,
          isDone: nextVal,
        );
        widget.onRemindersUpdated?.call();
      } catch (_) {}
    } else {
      _planDirty = true;
    }
  }

  Future<void> _tapSelectedZekr(AzkarItemModel zekr, {bool reset = false}) async {
    final dateStr = _formatDateIso(_selectedPlanDate);
    // Optimistic immediate UI count update
    setState(() {
      _azkar = _azkar.map((item) {
        if (item.key != zekr.key) return item;
        final nextCount = reset ? 0 : item.count + 1;
        return AzkarItemModel(
          key: item.key,
          title: item.title,
          subtitle: item.subtitle,
          count: nextCount,
          target: item.target,
          isCompleted: nextCount >= item.target,
        );
      }).toList();
    });
    try {
      final updated = await widget.apiClient.tapDailyZekr(
        userId: widget.user.id,
        planDate: dateStr,
        zekrKey: zekr.key,
        increment: 1,
        reset: reset,
      );
      if (mounted && updated.isNotEmpty) {
        setState(() => _azkar = updated);
      }
    } catch (_) {}
  }

  Future<void> _updatePrayerSettings({
    String? cityName,
    double? latitude,
    double? longitude,
    String? method,
    bool? notifyEnabled,
    int? leadMinutes,
    List<String>? enabledPrayers,
    int? tzOffset,
  }) async {
    final current = _prayerSchedule?.settings;
    if (_savingPrayer) return;
    setState(() => _savingPrayer = true);
    try {
      final updated = await widget.apiClient.savePrayerSettings(
        userId: widget.user.id,
        cityName: cityName ?? current?.cityName ?? 'القاهرة',
        latitude: latitude ?? current?.latitude ?? 30.0444,
        longitude: longitude ?? current?.longitude ?? 31.2357,
        method: method ?? current?.method ?? 'egypt',
        notifyEnabled: notifyEnabled ?? current?.notifyEnabled ?? false,
        leadMinutes: leadMinutes ?? current?.leadMinutes ?? 0,
        enabledPrayers: enabledPrayers ??
            current?.enabledPrayers ??
            const ['fajr', 'dhuhr', 'asr', 'maghrib', 'isha'],
        timezoneOffsetMinutes:
            tzOffset ?? DateTime.now().timeZoneOffset.inMinutes,
      );
      for (final rem in updated.syncedReminders) {
        final dt = DateTime.tryParse(rem.dueAt);
        if (dt != null && rem.status != 'done') {
          await NotificationService.instance.scheduleReminder(
            reminderId: rem.id,
            title: rem.title,
            dueAt: dt,
            notes: rem.notes,
          );
        }
      }
      widget.onRemindersUpdated?.call();
      if (mounted) {
        setState(() => _prayerSchedule = updated);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 2),
            content: Text(
              updated.settings.notifyEnabled
                  ? 'تم ضبط مواقيت الصلاة (${updated.settings.cityName}) وتفعيل ${updated.syncedReminders.length} تنبيه قادم 🕌🔔'
                  : 'تم تحديث إعدادات مواقيت الصلاة (${updated.settings.cityName})',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذر حفظ إعدادات الصلاة: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _savingPrayer = false);
    }
  }

  Future<void> _detectGpsForPrayer() async {
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.deniedForever ||
          perm == LocationPermission.denied) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('يمكنك اختيار محافظتك أو مدينتك من القائمة مباشرة.'),
            ),
          );
        }
        return;
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.low,
          timeLimit: Duration(seconds: 6),
        ),
      );
      await _updatePrayerSettings(
        cityName: 'موقعي الحالي 📍',
        latitude: pos.latitude,
        longitude: pos.longitude,
        tzOffset: DateTime.now().timeZoneOffset.inMinutes,
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('تعذر تحديد الموقع تلقائياً — اختر المدينة من القائمة.'),
          ),
        );
      }
    }
  }

  Widget _buildPrayerCard() {
    final sched = _prayerSchedule;
    if (sched == null) return const SizedBox.shrink();
    final settings = sched.settings;
    final nextP = sched.nextPrayer;
    final cityItems = <String>{
      ...sched.cities.map((c) => c.name),
      settings.cityName,
    }.toList();

    return Card(
      color: const Color(0xFF102333),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: AppTheme.teal.withValues(alpha: 0.34)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 10,
              runSpacing: 8,
              children: [
                const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.mosque_rounded, color: AppTheme.teal, size: 22),
                    SizedBox(width: 8),
                    Text(
                      'مواقيت الصلاة',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 155,
                      child: DropdownButtonFormField<String>(
                        initialValue: settings.cityName,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                        ),
                        items: cityItems
                            .map(
                              (city) => DropdownMenuItem(
                                value: city,
                                child: Text(
                                  city,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 12.5),
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: _savingPrayer
                            ? null
                            : (val) {
                                if (val == null) return;
                                final preset = sched.cities.where(
                                  (c) => c.name == val,
                                );
                                if (preset.isNotEmpty) {
                                  final c = preset.first;
                                  _updatePrayerSettings(
                                    cityName: c.name,
                                    latitude: c.lat,
                                    longitude: c.lon,
                                    method: c.method,
                                    tzOffset: c.tz,
                                  );
                                }
                              },
                      ),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: 'تحديد موقعي تلقائياً',
                      onPressed: _savingPrayer ? null : _detectGpsForPrayer,
                      icon: const Icon(
                        Icons.my_location_rounded,
                        size: 20,
                        color: AppTheme.teal,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            if (nextP != null) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: AppTheme.teal.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: AppTheme.teal.withValues(alpha: 0.45),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.schedule_rounded,
                        color: AppTheme.teal, size: 19),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'الصلاة القادمة: ${nextP.nameAr} — ${nextP.time12}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 13.5,
                          color: AppTheme.cream,
                        ),
                      ),
                    ),
                    if (nextP.remainingLabel != null)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.teal,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          nextP.remainingLabel!,
                          style: const TextStyle(
                            color: AppTheme.deepSpace,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (ctx, box) {
                final cols = box.maxWidth >= 560 ? 3 : 2;
                final cellW = (box.maxWidth - (cols - 1) * 8) / cols;
                return Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: sched.prayers.map((p) {
                    final isNext = nextP != null && nextP.key == p.key;
                    final notifyOn = settings.notifyEnabled &&
                        p.notifiable &&
                        settings.enabledPrayers.contains(p.key);
                    return Container(
                      width: cellW,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: isNext
                            ? AppTheme.teal.withValues(alpha: 0.12)
                            : AppTheme.deepSpace.withValues(alpha: 0.48),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isNext
                              ? AppTheme.teal
                              : Colors.white.withValues(alpha: 0.10),
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  p.nameAr,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: isNext
                                        ? AppTheme.teal
                                        : AppTheme.cream,
                                  ),
                                ),
                                Text(
                                  p.time12,
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w800,
                                    color: AppTheme.cream,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (p.notifiable)
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 28,
                                minHeight: 28,
                              ),
                              tooltip: notifyOn
                                  ? 'تنبيه ${p.nameAr} مفعّل'
                                  : 'تفعيل تنبيه ${p.nameAr}',
                              onPressed: _savingPrayer
                                  ? null
                                  : () {
                                      final nextSet = settings.enabledPrayers
                                          .toSet();
                                      if (notifyOn) {
                                        nextSet.remove(p.key);
                                      } else {
                                        nextSet.add(p.key);
                                      }
                                      _updatePrayerSettings(
                                        notifyEnabled: true,
                                        enabledPrayers: nextSet.toList(),
                                      );
                                    },
                              icon: Icon(
                                notifyOn
                                    ? Icons.notifications_active_rounded
                                    : Icons.notifications_none_rounded,
                                size: 18,
                                color: notifyOn
                                    ? AppTheme.teal
                                    : AppTheme.mutedText,
                              ),
                            ),
                        ],
                      ),
                    );
                  }).toList(),
                );
              },
            ),
            const SizedBox(height: 10),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              value: settings.notifyEnabled,
              onChanged: _savingPrayer
                  ? null
                  : (val) => _updatePrayerSettings(notifyEnabled: val),
              title: const Text(
                'إشعارات أوقات الصلاة 🔔',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
              ),
              subtitle: const Text(
                'يُرسل تنبيه في ميعاد الصلاة وتُضاف تلقائياً للتذكيرات',
                style: TextStyle(fontSize: 11.5, color: AppTheme.mutedText),
              ),
            ),
            if (settings.notifyEnabled) ...[
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text(
                    'وقت التنبيه:',
                    style: TextStyle(fontSize: 12, color: AppTheme.mutedText),
                  ),
                  for (final mins in const [0, 5, 10, 15])
                    ChoiceChip(
                      visualDensity: VisualDensity.compact,
                      label: Text(
                        mins == 0 ? 'عند الأذان' : 'قبل بـ $mins د',
                        style: const TextStyle(fontSize: 11.5),
                      ),
                      selected: settings.leadMinutes == mins,
                      onSelected: _savingPrayer
                          ? null
                          : (_) => _updatePrayerSettings(leadMinutes: mins),
                    ),
                ],
              ),
              if (kIsWeb &&
                  !_pushGranted &&
                  widget.onEnableNotificationsRequested != null) ...[
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () async {
                    final ok = await widget.onEnableNotificationsRequested!();
                    if (mounted && ok) {
                      setState(() => _pushGranted = true);
                    }
                  },
                  icon: const Icon(Icons.notifications_active_outlined,
                      size: 17),
                  label: const Text(
                    'فعّل إشعارات المتصفح ليصلك الأذان حتى لو التطبيق مقفول',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _toggleSpeakBrief() async {
    if (_brief == null) return;
    if (_speakingBrief || _loadingBriefVoice) {
      stopSpeaking();
      setState(() {
        _speakingBrief = false;
        _loadingBriefVoice = false;
      });
      return;
    }
    if (!kIsWeb) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('الاستماع الصوتي متاح حالياً في نسخة الويب 🌐'),
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }
    stopSpeaking();
    setState(() => _loadingBriefVoice = true);
    final briefText =
        '${_brief!.headline}. ${_brief!.message} ${_brief!.checkinQuestion}';
    try {
      final res = await widget.apiClient.synthesizeSpeech(
        userId: widget.user.id,
        text: briefText,
        voiceGender: widget.user.voiceGender,
        baselineRole: widget.user.baselineRole,
        locale: widget.user.locale,
      );
      final b64 = (res['audio_base64'] as String?) ?? '';
      final mime = (res['mime_type'] as String?) ?? 'audio/wav';
      if (b64.isNotEmpty && mounted) {
        setState(() {
          _loadingBriefVoice = false;
          _speakingBrief = true;
        });
        final playRes = playAudioBase64(
          b64,
          mime,
          onEnded: () {
            if (mounted) setState(() => _speakingBrief = false);
          },
        );
        if (playRes == 'OK') return;
      }
    } catch (_) {
      // Fallback to browser voice synthesis
    }
    if (!mounted) return;
    setState(() {
      _loadingBriefVoice = false;
      _speakingBrief = true;
    });
    final fb = speakText(
      briefText,
      preferredLang: widget.user.locale.startsWith('ar') ? 'ar-EG' : 'en-US',
      voiceGender: widget.user.voiceGender,
      onEnded: () {
        if (mounted) setState(() => _speakingBrief = false);
      },
    );
    if (fb != 'OK' && mounted) {
      setState(() => _speakingBrief = false);
    }
  }

  void _onExternalRefresh() {
    _loadAll();
  }

  Future<void> _loadAll() async {
    try {
      final dateStr = _formatDateIso(_selectedPlanDate);
      final pushFuture =
          kIsWeb ? getBrowserPushStatus() : Future.value(const <String, dynamic>{});
      final results = await Future.wait([
        widget.apiClient.getDailyBrief(widget.user.id),
        widget.apiClient.getWeeklyInsights(widget.user.id),
        widget.apiClient.listMoodLogs(widget.user.id),
        widget.apiClient.listHabits(widget.user.id),
        widget.apiClient.getDailyPlan(widget.user.id, planDate: dateStr)
            .catchError(
              (_) => DailyPlanDayModel(planDate: dateStr, items: const [], azkar: const []),
            ),
        widget.apiClient.getPrayerTimes(widget.user.id)
            .then<PrayerScheduleModel?>((v) => v)
            .catchError((_) => null),
        pushFuture,
      ]);
      if (mounted) {
        final plan = results[4] as DailyPlanDayModel;
        final prayer = results[5] as PrayerScheduleModel?;
        final pushSt = results[6] as Map<String, dynamic>;
        setState(() {
          _brief = results[0] as DailyBriefModel;
          _insights = results[1] as WeeklyInsightsModel;
          _moods = results[2] as List<MoodLogModel>;
          _habits = results[3] as List<HabitModel>;
          if (!_planDirty) {
            _savedPlanItems = plan.items;
            _rebuildDraftRowsFromSaved();
          }
          if (plan.azkar.isNotEmpty) {
            _azkar = plan.azkar;
          }
          if (prayer != null) {
            _prayerSchedule = prayer;
          }
          if (kIsWeb && pushSt['permission'] == 'granted') {
            _pushGranted = true;
          }
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _saveMood() async {
    setState(() => _savingMood = true);
    try {
      await widget.apiClient.createMoodLog(
        userId: widget.user.id,
        mood: _selectedMood,
        energy: _selectedEnergy,
        note: _moodNoteCtrl.text.trim().isEmpty ? null : _moodNoteCtrl.text.trim(),
      );
      _moodNoteCtrl.clear();
      await _loadAll();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم تسجيل حالتك اليومية ✅')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذر الحفظ: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _savingMood = false);
    }
  }

  Future<void> _addHabit() async {
    final title = _habitTitleCtrl.text.trim();
    if (title.isEmpty) return;
    setState(() => _addingHabit = true);
    try {
      await widget.apiClient.createHabit(userId: widget.user.id, title: title);
      _habitTitleCtrl.clear();
      await _loadAll();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذر إضافة العادة: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _addingHabit = false);
    }
  }

  String _todayIsoDate() {
    final now = DateTime.now();
    final m = now.month.toString().padLeft(2, '0');
    final d = now.day.toString().padLeft(2, '0');
    return '${now.year}-$m-$d';
  }

  String _moodLabel(String key) {
    for (final opt in _moodOptions) {
      if (opt.$1 == key) return opt.$2;
    }
    return key;
  }

  @override
  Widget build(BuildContext context) {
    if (_loading && _brief == null && _insights == null) {
      return const Center(child: CircularProgressIndicator());
    }

    final todayStr = _todayIsoDate();
    final isWide = MediaQuery.sizeOf(context).width >= 880;
    final activeMilestone = _milestoneBanner ?? _brief?.streakMilestone;

    final briefWidget = _brief == null
        ? const SizedBox.shrink()
        : Card(
            color: AppTheme.cardElevated,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _brief!.period == 'morning'
                                ? Icons.wb_sunny_rounded
                                : Icons.nights_stay_rounded,
                            color: AppTheme.coral,
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              _brief!.headline,
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                      FilledButton.tonalIcon(
                        onPressed: _toggleSpeakBrief,
                        icon: _loadingBriefVoice
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : _speakingBrief
                                ? const VoiceWaveformBadge(
                                    active: true,
                                    color: AppTheme.coral,
                                  )
                                : const Icon(Icons.headphones_rounded, size: 18),
                        label: Text(
                          _loadingBriefVoice
                              ? 'جاري...'
                              : _speakingBrief
                                  ? 'إيقاف'
                                  : (_brief!.period == 'morning'
                                      ? 'اسمع رسالة الصباح 🎧'
                                      : 'اسمع رسالة المساء 🎧'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(_brief!.message, style: const TextStyle(height: 1.4)),
                  const SizedBox(height: 8),
                  Text(
                    _brief!.checkinQuestion,
                    style: const TextStyle(
                      color: AppTheme.teal,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
          );

    final milestoneWidget = activeMilestone == null
        ? const SizedBox.shrink()
        : Container(
            margin: const EdgeInsets.only(top: 12),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  AppTheme.coral.withValues(alpha: 0.24),
                  AppTheme.teal.withValues(alpha: 0.18),
                ],
              ),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppTheme.coral.withValues(alpha: 0.5)),
            ),
            child: Row(
              children: [
                const Icon(Icons.emoji_events_rounded, color: Colors.amber, size: 28),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    activeMilestone,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 14,
                    ),
                  ),
                ),
              ],
            ),
          );

    final habitsWidget = Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.local_fire_department_rounded, color: AppTheme.coral),
                SizedBox(width: 8),
                Text(
                  'العادات اليومية وسلسلة الإنجاز 🔥',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _habitTitleCtrl,
                    decoration: const InputDecoration(
                      hintText: 'عادة جديدة (مثال: مذاكرة 30 دقيقة)',
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _addingHabit ? null : _addHabit,
                  child: Text(_addingHabit ? '...' : 'إضافة'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (_habits.isEmpty)
              const Text(
                'أضف عادتك الأولى لبدء عداد الأيام المتتالية (مفاجأة عند 7 أيام 🔥)',
                style: TextStyle(color: AppTheme.mutedText, fontSize: 12),
              )
            else
              ..._habits.map((h) {
                final doneToday = h.lastCheckinDate == todayStr;
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(h.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(
                    'السلسلة الحالية: 🔥 ${h.currentStreak} يوم • الأعلى: ${h.bestStreak}',
                    style: const TextStyle(color: AppTheme.mutedText, fontSize: 12),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      FilledButton.tonal(
                        onPressed: doneToday
                            ? null
                            : () async {
                                final messenger = ScaffoldMessenger.of(context);
                                try {
                                  final res = await widget.apiClient.checkinHabit(
                                    h.id,
                                    localDate: todayStr,
                                  );
                                  if (!mounted) return;
                                  if (res.milestoneMessage != null) {
                                    setState(() => _milestoneBanner = res.milestoneMessage);
                                    messenger.showSnackBar(
                                      SnackBar(content: Text(res.milestoneMessage!)),
                                    );
                                  }
                                  await _loadAll();
                                } catch (e) {
                                  if (mounted) {
                                    messenger.showSnackBar(
                                      SnackBar(content: Text('تعذر تسجيل العادة: $e')),
                                    );
                                  }
                                }
                              },
                        child: Text(doneToday ? 'تم اليوم ✅' : 'أنجزتها 🔥'),
                      ),
                      IconButton(
                        icon: const Icon(Icons.delete_outline, size: 18),
                        onPressed: () async {
                          final messenger = ScaffoldMessenger.of(context);
                          try {
                            await widget.apiClient.deleteHabit(h.id);
                            await _loadAll();
                          } catch (e) {
                            if (mounted) {
                              messenger.showSnackBar(
                                SnackBar(content: Text('تعذر حذف العادة: $e')),
                              );
                            }
                          }
                        },
                      ),
                    ],
                  ),
                );
              }),
          ],
        ),
      ),
    );

    final moodWidget = Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'سجل يومك ومزاجك',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            const Text(
              'تأمل ذاتي غير تشخيصي يساعد في متابعة طاقتك وإنتاجيتك',
              style: TextStyle(color: AppTheme.mutedText, fontSize: 11),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: _moodOptions.map((opt) {
                return ChoiceChip(
                  label: Text(opt.$2),
                  selected: _selectedMood == opt.$1,
                  onSelected: (_) => setState(() => _selectedMood = opt.$1),
                );
              }).toList(),
            ),
            const SizedBox(height: 10),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 6,
              runSpacing: 6,
              children: [
                const Text('مستوى الطاقة:', style: TextStyle(fontSize: 13)),
                for (var e = 1; e <= 5; e++)
                  ChoiceChip(
                    visualDensity: VisualDensity.compact,
                    label: Text('$e'),
                    selected: _selectedEnergy == e,
                    onSelected: (_) => setState(() => _selectedEnergy = e),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _moodNoteCtrl,
              decoration: const InputDecoration(
                labelText: 'ملاحظة قصيرة عن يومك (اختياري)',
                isDense: true,
              ),
            ),
            const SizedBox(height: 10),
            ElevatedButton.icon(
              onPressed: _savingMood ? null : _saveMood,
              icon: const Icon(Icons.edit_note_rounded),
              label: Text(_savingMood ? 'جاري التسجيل...' : 'حفظ حالة اليوم'),
            ),
            if (_moods.isNotEmpty) ...[
              const Divider(height: 20),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: _moods
                    .take(5)
                    .map(
                      (m) => Chip(
                        label: Text('${_moodLabel(m.mood)} • طاقة ${m.energy}/5'),
                      ),
                    )
                    .toList(),
              ),
            ],
          ],
        ),
      ),
    );

    final insightsWidget = _insights == null
        ? const SizedBox.shrink()
        : Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.insights_rounded, color: AppTheme.teal),
                      SizedBox(width: 8),
                      Text(
                        'ملخص الأسبوع الذكي',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      _StatTile(
                        label: 'مهام منجزة (7 أيام)',
                        value: '${_insights!.completedReminders7d}',
                      ),
                      _StatTile(
                        label: 'أكثر يوم إنتاجية',
                        value: _insights!.mostProductiveDay ?? '—',
                      ),
                      _StatTile(
                        label: 'أعلى سلسلة عادات',
                        value: '${_insights!.bestHabitStreak} 🔥',
                      ),
                      _StatTile(
                        label: 'متوسط الطاقة',
                        value: _insights!.averageEnergy7d != null
                            ? '${_insights!.averageEnergy7d}/5'
                            : '—',
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );

    final todayDateOnly = DateTime(
      DateTime.now().year,
      DateTime.now().month,
      DateTime.now().day,
    );
    final dayOffset = _selectedPlanDate.difference(todayDateOnly).inDays;
    final dayTitleLabel = dayOffset == 0
        ? 'اليوم (${_arabicWeekday(_selectedPlanDate.weekday)} ${_selectedPlanDate.day} ${_arabicMonth(_selectedPlanDate.month)})'
        : dayOffset == 1
            ? 'بكرة (${_arabicWeekday(_selectedPlanDate.weekday)} ${_selectedPlanDate.day} ${_arabicMonth(_selectedPlanDate.month)})'
            : '${_arabicWeekday(_selectedPlanDate.weekday)} ${_selectedPlanDate.day} ${_arabicMonth(_selectedPlanDate.month)}';
    final categoriesUsed = _draftPlanRows
        .map((e) => e.category.trim())
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList();
    final categoriesSubtitle = categoriesUsed.isEmpty
        ? 'اكتب كل تفاصيل مهامك أو موادك وأنا هفكرك في ميعادها'
        : categoriesUsed.join(' • ');

    final dailyPlanListWidget = Card(
      color: const Color(0xFF10282C),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: AppTheme.teal.withValues(alpha: 0.36)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        dayTitleLabel,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.cream,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        categoriesSubtitle,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppTheme.teal,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                _CalendarTearOffBadge(
                  weekday: _arabicWeekday(_selectedPlanDate.weekday),
                  day: _selectedPlanDate.day,
                  month: _arabicMonth(_selectedPlanDate.month),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    foregroundColor: AppTheme.cream,
                    side: BorderSide(color: Colors.white.withValues(alpha: 0.16)),
                  ),
                  onPressed: _loadingPlan
                      ? null
                      : () => _loadDailyPlanOnly(
                            _selectedPlanDate.subtract(const Duration(days: 1)),
                          ),
                  icon: const Icon(Icons.chevron_left_rounded, size: 18),
                  label: const Text('السابق', style: TextStyle(fontSize: 12)),
                ),
                const SizedBox(width: 6),
                if (dayOffset != 0)
                  TextButton(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: _loadingPlan
                        ? null
                        : () => _loadDailyPlanOnly(todayDateOnly),
                    child: const Text('الرجوع لليوم', style: TextStyle(fontSize: 12)),
                  ),
                const Spacer(),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    foregroundColor: AppTheme.cream,
                    side: BorderSide(color: Colors.white.withValues(alpha: 0.16)),
                  ),
                  onPressed: _loadingPlan
                      ? null
                      : () => _loadDailyPlanOnly(
                            _selectedPlanDate.add(const Duration(days: 1)),
                          ),
                  icon: const Icon(Icons.chevron_right_rounded, size: 18),
                  label: const Text('التالي', style: TextStyle(fontSize: 12)),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              '✏️ غيّر، ضيف، أو امسح... حط كل تفاصيل يومك ومواعيد التذكير براحتك:',
              style: TextStyle(color: AppTheme.mutedText, fontSize: 12),
            ),
            const SizedBox(height: 12),
            if (_loadingPlan)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Center(child: CircularProgressIndicator(color: AppTheme.teal)),
              )
            else if (_draftPlanRows.isEmpty)
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppTheme.deepSpace.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
                ),
                child: const Text(
                  'لسه مفيش تفاصيل لليوم ده.\nاضغط "+ ضيف مهمة" واكتب تفاصيل دروسك أو شغلك واختار وقت التذكير.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppTheme.mutedText, height: 1.5),
                ),
              )
            else
              for (int i = 0; i < _draftPlanRows.length; i++)
                Builder(
                  builder: (ctx) {
                    final row = _draftPlanRows[i];
                    final dropdownItems = <String>{
                      ..._presetCategories,
                      if (row.category.trim().isNotEmpty) row.category.trim(),
                    }.toList();
                    return Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppTheme.deepSpace.withValues(alpha: 0.50),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: row.isDone
                              ? AppTheme.teal.withValues(alpha: 0.45)
                              : Colors.white.withValues(alpha: 0.12),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Checkbox(
                                value: row.isDone,
                                activeColor: AppTheme.teal,
                                onChanged: (v) =>
                                    _toggleDraftDone(row, v ?? false),
                              ),
                              Expanded(
                                child: DropdownButtonFormField<String>(
                                  initialValue: row.category,
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                    isDense: true,
                                    contentPadding: EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 8,
                                    ),
                                  ),
                                  items: [
                                    ...dropdownItems.map(
                                      (cat) => DropdownMenuItem(
                                        value: cat,
                                        child: Text(
                                          cat,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ),
                                    const DropdownMenuItem(
                                      value: '__custom__',
                                      child: Text('✏️ اكتب مادة/تصنيف خاص...'),
                                    ),
                                  ],
                                  onChanged: (val) {
                                    if (val == '__custom__') {
                                      _pickCustomCategory(row);
                                    } else if (val != null) {
                                      setState(() {
                                        row.category = val;
                                        _planDirty = true;
                                      });
                                    }
                                  },
                                ),
                              ),
                              const SizedBox(width: 6),
                              IconButton(
                                tooltip: 'حذف المهمة',
                                icon: const Icon(
                                  Icons.close_rounded,
                                  color: AppTheme.danger,
                                ),
                                onPressed: () => setState(() {
                                  final removed = _draftPlanRows.removeAt(i);
                                  removed.dispose();
                                  _planDirty = true;
                                }),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: row.detailsCtrl,
                            minLines: 1,
                            maxLines: 3,
                            onChanged: (_) {
                              if (!_planDirty) {
                                setState(() => _planDirty = true);
                              }
                            },
                            style: TextStyle(
                              decoration: row.isDone
                                  ? TextDecoration.lineThrough
                                  : null,
                              color: row.isDone
                                  ? AppTheme.mutedText
                                  : AppTheme.cream,
                            ),
                            decoration: const InputDecoration(
                              hintText:
                                  'التفاصيل: مثال Unit 1 • Lessons 1+2 + حل 20 سؤال',
                              isDense: true,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 8,
                            children: [
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  foregroundColor: row.remindEnabled
                                      ? AppTheme.teal
                                      : AppTheme.mutedText,
                                  side: BorderSide(
                                    color: (row.remindEnabled
                                            ? AppTheme.teal
                                            : Colors.white)
                                        .withValues(alpha: 0.25),
                                  ),
                                ),
                                onPressed: () => _pickReminderTime(row),
                                icon: const Icon(Icons.access_time_rounded,
                                    size: 16),
                                label: Text(
                                  'تذكير: ${_formatTime12h(row.remindAtTime)}',
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Text(
                                    'فكّرني 🔔',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: AppTheme.mutedText,
                                    ),
                                  ),
                                  Switch(
                                    value: row.remindEnabled,
                                    onChanged: (v) => setState(() {
                                      row.remindEnabled = v;
                                      row.remindAtTime ??= _defaultNextHourTime();
                                      _planDirty = true;
                                    }),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _addBlankPlanRow,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppTheme.cream,
                      side: BorderSide(color: AppTheme.teal.withValues(alpha: 0.45)),
                    ),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('+ ضيف مهمة'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: !_planDirty
                        ? null
                        : () => setState(_rebuildDraftRowsFromSaved),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppTheme.cream,
                      side: BorderSide(color: Colors.white.withValues(alpha: 0.2)),
                    ),
                    icon: const Icon(Icons.restore_rounded, size: 18),
                    label: const Text('رجّع الأصل'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: !_planDirty
                        ? null
                        : () => setState(_rebuildDraftRowsFromSaved),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppTheme.mutedText,
                      side: BorderSide(color: Colors.white.withValues(alpha: 0.16)),
                    ),
                    child: const Text('إلغاء'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: ElevatedButton.icon(
                    onPressed: _savingPlan ? null : _saveDailyPlan,
                    icon: _savingPlan
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: AppTheme.deepSpace,
                            ),
                          )
                        : const Icon(Icons.save_rounded, size: 18),
                    label: Text(
                      _savingPlan ? 'جاري الحفظ...' : 'حفظ وتفعيل التذكيرات',
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );

    final completedAzkarCount = _azkar.where((z) => z.isCompleted).length;
    final activeZekr = _azkar.isEmpty
        ? null
        : _azkar[_selectedZekrIdx.clamp(0, _azkar.length - 1)];

    final azkarWidget = activeZekr == null
        ? const SizedBox.shrink()
        : Card(
            color: const Color(0xFF10282C),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: BorderSide(color: AppTheme.teal.withValues(alpha: 0.30)),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.nights_stay_outlined,
                          color: AppTheme.amberGlow, size: 20),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'أذكاري',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      Text(
                        'كملت $completedAzkarCount من ${_azkar.length} أذكار',
                        style: const TextStyle(
                          color: AppTheme.teal,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'دوس على العداد كل مرة تقول الذكر... ربنا يتقبل منك 🤍',
                    style: TextStyle(color: AppTheme.mutedText, fontSize: 12),
                  ),
                  const SizedBox(height: 10),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (int idx = 0; idx < _azkar.length; idx++)
                          Padding(
                            padding: const EdgeInsetsDirectional.only(end: 6),
                            child: ChoiceChip(
                              visualDensity: VisualDensity.compact,
                              selected: _selectedZekrIdx == idx,
                              label: Text(
                                '${_azkar[idx].title} (${_azkar[idx].count}/${_azkar[idx].target})',
                                style: const TextStyle(fontSize: 11.5),
                              ),
                              onSelected: (_) =>
                                  setState(() => _selectedZekrIdx = idx),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppTheme.deepSpace.withValues(alpha: 0.50),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: activeZekr.isCompleted
                            ? AppTheme.teal
                            : Colors.white.withValues(alpha: 0.12),
                      ),
                    ),
                    child: Row(
                      children: [
                        InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () => _tapSelectedZekr(activeZekr),
                          child: SizedBox(
                            width: 88,
                            height: 88,
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                SizedBox(
                                  width: 82,
                                  height: 82,
                                  child: CircularProgressIndicator(
                                    value: (activeZekr.count /
                                            (activeZekr.target > 0
                                                ? activeZekr.target
                                                : 1))
                                        .clamp(0.0, 1.0),
                                    strokeWidth: 5.5,
                                    backgroundColor:
                                        Colors.white.withValues(alpha: 0.12),
                                    color: AppTheme.teal,
                                  ),
                                ),
                                Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      '${activeZekr.count}',
                                      style: const TextStyle(
                                        fontSize: 20,
                                        fontWeight: FontWeight.w800,
                                        color: AppTheme.cream,
                                      ),
                                    ),
                                    Text(
                                      'من ${activeZekr.target}',
                                      style: const TextStyle(
                                        fontSize: 10.5,
                                        color: AppTheme.mutedText,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                activeZekr.title,
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                  color: AppTheme.cream,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                activeZekr.subtitle,
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: AppTheme.mutedText,
                                  height: 1.4,
                                ),
                              ),
                              const SizedBox(height: 6),
                              TextButton.icon(
                                style: TextButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  padding: EdgeInsets.zero,
                                ),
                                onPressed: () =>
                                    _tapSelectedZekr(activeZekr, reset: true),
                                icon: const Icon(Icons.refresh_rounded, size: 15),
                                label: const Text(
                                  'تصفير العداد',
                                  style: TextStyle(fontSize: 11.5),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 940),
        child: RefreshIndicator(
          onRefresh: _loadAll,
          child: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.all(16),
            children: [
              const Text(
                'يومي',
                style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 2),
              const Text(
                'خطتك ومهامك لليوم',
                style: TextStyle(color: AppTheme.mutedText, fontSize: 12.5),
              ),
              const SizedBox(height: 12),
              dailyPlanListWidget,
              if (_prayerSchedule != null) ...[
                const SizedBox(height: 12),
                _buildPrayerCard(),
              ],
              if (_azkar.isNotEmpty) ...[
                const SizedBox(height: 12),
                azkarWidget,
              ],
              const SizedBox(height: 12),
              briefWidget,
          milestoneWidget,
          const SizedBox(height: 14),
          if (isWide)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: habitsWidget),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    children: [
                      moodWidget,
                      const SizedBox(height: 14),
                      insightsWidget,
                    ],
                  ),
                ),
              ],
            )
          else ...[
            habitsWidget,
            const SizedBox(height: 14),
            moodWidget,
            const SizedBox(height: 14),
            insightsWidget,
          ],
        ],
      ),
        ),
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  final String label;
  final String value;

  const _StatTile({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 148,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.cardElevated,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: AppTheme.teal,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: const TextStyle(color: AppTheme.mutedText, fontSize: 11),
          ),
        ],
      ),
    );
  }
}

class _CalendarTearOffBadge extends StatelessWidget {
  final String weekday;
  final int day;
  final String month;

  const _CalendarTearOffBadge({
    required this.weekday,
    required this.day,
    required this.month,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 58,
      decoration: BoxDecoration(
        color: AppTheme.cream,
        borderRadius: BorderRadius.circular(10),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.25),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 3),
            color: AppTheme.danger,
            alignment: Alignment.center,
            child: Text(
              weekday,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 10,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
            child: Column(
              children: [
                Text(
                  '$day',
                  style: const TextStyle(
                    color: AppTheme.deepSpace,
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                    height: 1.0,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  month,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFF475569),
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
