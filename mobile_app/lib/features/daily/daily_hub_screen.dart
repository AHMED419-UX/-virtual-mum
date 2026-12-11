import 'package:flutter/material.dart';

import '../../core/api/api_client.dart';
import '../../core/models/models.dart';
import '../../core/theme/app_theme.dart';

class DailyHubScreen extends StatefulWidget {
  final VirtualMumApiClient apiClient;
  final UserProfile user;
  final Listenable? refreshTrigger;

  const DailyHubScreen({
    super.key,
    required this.apiClient,
    required this.user,
    this.refreshTrigger,
  });

  @override
  State<DailyHubScreen> createState() => _DailyHubScreenState();
}

class _DailyHubScreenState extends State<DailyHubScreen> {
  DailyBriefModel? _brief;
  WeeklyInsightsModel? _insights;
  List<MoodLogModel> _moods = [];
  List<HabitModel> _habits = [];
  bool _loading = true;

  String _selectedMood = 'happy';
  int _selectedEnergy = 4;
  final _moodNoteCtrl = TextEditingController();
  final _habitTitleCtrl = TextEditingController();
  bool _savingMood = false;
  bool _addingHabit = false;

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
    _moodNoteCtrl.dispose();
    _habitTitleCtrl.dispose();
    super.dispose();
  }

  void _onExternalRefresh() {
    _loadAll();
  }

  Future<void> _loadAll() async {
    try {
      final results = await Future.wait([
        widget.apiClient.getDailyBrief(widget.user.id),
        widget.apiClient.getWeeklyInsights(widget.user.id),
        widget.apiClient.listMoodLogs(widget.user.id),
        widget.apiClient.listHabits(widget.user.id),
      ]);
      if (mounted) {
        setState(() {
          _brief = results[0] as DailyBriefModel;
          _insights = results[1] as WeeklyInsightsModel;
          _moods = results[2] as List<MoodLogModel>;
          _habits = results[3] as List<HabitModel>;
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

    return RefreshIndicator(
      onRefresh: _loadAll,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_brief != null)
            Card(
              color: AppTheme.cardElevated,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          _brief!.period == 'morning'
                              ? Icons.wb_sunny_rounded
                              : Icons.nights_stay_rounded,
                          color: AppTheme.coral,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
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
            ),
          const SizedBox(height: 14),

          // --- Habit Tracker & Streaks ---
          Card(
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
                      'أضف عادتك الأولى لبدء عداد الأيام المتتالية 🔥',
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
                                      await widget.apiClient.checkinHabit(
                                        h.id,
                                        localDate: todayStr,
                                      );
                                      await _loadAll();
                                    },
                              child: Text(doneToday ? 'تم اليوم ✅' : 'أنجزتها 🔥'),
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete_outline, size: 18),
                              onPressed: () async {
                                await widget.apiClient.deleteHabit(h.id);
                                await _loadAll();
                              },
                            ),
                          ],
                        ),
                      );
                    }),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),

          // --- Mood Journal (Non-diagnostic self-reflection) ---
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'سجل يومك والمزاج (Mood Journal)',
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
                  Row(
                    children: [
                      const Text('مستوى الطاقة:', style: TextStyle(fontSize: 13)),
                      const SizedBox(width: 8),
                      for (var e = 1; e <= 5; e++)
                        Padding(
                          padding: const EdgeInsetsDirectional.only(start: 4),
                          child: ChoiceChip(
                            label: Text('$e'),
                            selected: _selectedEnergy == e,
                            onSelected: (_) => setState(() => _selectedEnergy = e),
                          ),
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
          ),
          const SizedBox(height: 14),

          // --- Weekly Insights ---
          if (_insights != null)
            Card(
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
                          'ملخص الأسبوع (Weekly Insights)',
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
            ),
        ],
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
