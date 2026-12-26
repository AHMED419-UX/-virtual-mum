import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../models/models.dart';
import '../theme/app_theme.dart';
import 'focus_start_sheet.dart';

class _DraftDecision {
  String action; // keep | tomorrow | later
  String? targetDate;
  bool moveReminder;

  _DraftDecision({
    this.action = 'keep',
    this.targetDate,
    this.moveReminder = false,
  });
}

class _DraftTomorrowPriority {
  final String? id;
  final String category;
  final TextEditingController ctrl;

  _DraftTomorrowPriority({
    this.id,
    required this.category,
    required String details,
  }) : ctrl = TextEditingController(text: details);

  void dispose() => ctrl.dispose();
}

/// Non-blocking collapsible «اقفل اليوم» card inside Daily Hub.
/// Neutral factual summary only; no task or reminder moves until user taps «حفظ خطة الغد».
class DailyClosureCard extends StatefulWidget {
  final VirtualMumApiClient apiClient;
  final String userId;
  final String planDate;
  final VoidCallback onClose;
  final VoidCallback onSaved;
  final VoidCallback onAddTaskSuggested;
  final VoidCallback onStartFocusSuggested;
  final FocusSessionController? focusController;
  final VoidCallback? onOpenFocusSession;

  const DailyClosureCard({
    super.key,
    required this.apiClient,
    required this.userId,
    required this.planDate,
    required this.onClose,
    required this.onSaved,
    required this.onAddTaskSuggested,
    required this.onStartFocusSuggested,
    this.focusController,
    this.onOpenFocusSession,
  });

  @override
  State<DailyClosureCard> createState() => _DailyClosureCardState();
}

class _DailyClosureCardState extends State<DailyClosureCard> {
  DailyClosureSummaryModel? _summary;
  bool _loading = true;
  bool _saving = false;
  String? _error;
  final Map<String, _DraftDecision> _decisions = {};
  final List<_DraftTomorrowPriority> _tomorrowPriorities = [];
  final TextEditingController _noteCtrl = TextEditingController();
  String _lastSessionFingerprint = '';

  String _sessionFingerprint(FocusSessionModel? s) =>
      s == null ? '' : '${s.id}:${s.status}:${s.expiredWhileAway}';

  void _onFocusControllerChanged() {
    if (!mounted) return;
    final nextFp = _sessionFingerprint(widget.focusController?.activeSession);
    if (nextFp != _lastSessionFingerprint) {
      _lastSessionFingerprint = nextFp;
      if (!_loading && !_saving) {
        _load();
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _lastSessionFingerprint =
        _sessionFingerprint(widget.focusController?.activeSession);
    widget.focusController?.addListener(_onFocusControllerChanged);
    _load();
  }

  @override
  void didUpdateWidget(covariant DailyClosureCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusController != widget.focusController) {
      oldWidget.focusController?.removeListener(_onFocusControllerChanged);
      _lastSessionFingerprint =
          _sessionFingerprint(widget.focusController?.activeSession);
      widget.focusController?.addListener(_onFocusControllerChanged);
    }
    if (oldWidget.planDate != widget.planDate) {
      _load();
    }
  }

  @override
  void dispose() {
    widget.focusController?.removeListener(_onFocusControllerChanged);
    _noteCtrl.dispose();
    for (final p in _tomorrowPriorities) {
      p.dispose();
    }
    super.dispose();
  }

  void _clearPriorities() {
    for (final p in _tomorrowPriorities) {
      p.dispose();
    }
    _tomorrowPriorities.clear();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final sum = await widget.apiClient.getDailyClosure(
        widget.userId,
        planDate: widget.planDate,
      );
      if (!mounted) return;
      _decisions.clear();
      for (final item in sum.incompleteItems) {
        final savedMatch = sum.existingClosure?.decisions.firstWhere(
          (d) => d['item_id'] == item.id,
          orElse: () => const {},
        );
        _decisions[item.id] = _DraftDecision(
          action: (savedMatch?['action'] as String?) ?? 'keep',
          targetDate: savedMatch?['target_date'] as String?,
          moveReminder: (savedMatch?['move_reminder'] as bool?) ?? false,
        );
      }
      _clearPriorities();
      final prevPriorities = sum.existingClosure?.tomorrowPriorities ?? const [];
      if (prevPriorities.isNotEmpty) {
        for (final pr in prevPriorities.take(3)) {
          _tomorrowPriorities.add(
            _DraftTomorrowPriority(
              id: pr['id'] as String?,
              category: (pr['category'] as String?) ?? 'مهامي',
              details: (pr['details'] as String?) ?? '',
            ),
          );
        }
      } else {
        for (final tm in sum.tomorrowItems.take(3)) {
          _tomorrowPriorities.add(
            _DraftTomorrowPriority(
              id: tm.id,
              category: tm.category,
              details: tm.details,
            ),
          );
        }
      }
      _noteCtrl.text = sum.existingClosure?.note ?? '';
      setState(() {
        _summary = sum;
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = friendlyUiError(e, fallback: 'تعذر تحميل ملخص إقفال اليوم.');
        });
      }
    }
  }

  void _setDecisionAction(
    DailyClosureIncompleteItemModel item,
    String action, {
    String? laterDate,
  }) {
    setState(() {
      final cur = _decisions.putIfAbsent(item.id, () => _DraftDecision());
      cur.action = action;
      cur.targetDate = laterDate;

      if (action == 'tomorrow') {
        final exists = _tomorrowPriorities.any((p) => p.id == item.id);
        if (!exists && _tomorrowPriorities.length < 3) {
          _tomorrowPriorities.add(
            _DraftTomorrowPriority(
              id: item.id,
              category: item.category,
              details: item.details,
            ),
          );
        }
      } else {
        final idx = _tomorrowPriorities.indexWhere((p) => p.id == item.id);
        if (idx >= 0) {
          final removed = _tomorrowPriorities.removeAt(idx);
          removed.dispose();
        }
      }
    });
  }

  Future<void> _pickLaterDate(DailyClosureIncompleteItemModel item) async {
    final base = DateTime.tryParse(widget.planDate) ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: base.add(const Duration(days: 2)),
      firstDate: base.add(const Duration(days: 1)),
      lastDate: base.add(const Duration(days: 365)),
    );
    if (picked != null && mounted) {
      final iso =
          '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
      _setDecisionAction(item, 'later', laterDate: iso);
    }
  }

  void _movePriority(int idx, int delta) {
    final target = idx + delta;
    if (target < 0 || target >= _tomorrowPriorities.length) return;
    setState(() {
      final item = _tomorrowPriorities.removeAt(idx);
      _tomorrowPriorities.insert(target, item);
    });
  }

  void _removePriority(int idx) {
    setState(() {
      final removed = _tomorrowPriorities.removeAt(idx);
      removed.dispose();
    });
  }

  void _addCustomPriority() {
    if (_tomorrowPriorities.length >= 3) return;
    setState(() {
      _tomorrowPriorities.add(
        _DraftTomorrowPriority(
          category: 'أولوية',
          details: '',
        ),
      );
    });
  }

  bool _isLinkedToOpenSession(
    DailyClosureIncompleteItemModel item,
    FocusSessionModel? openSess,
  ) {
    if (openSess == null) return false;
    if (openSess.status != 'active' && openSess.status != 'paused') {
      return false;
    }
    if (openSess.sourceType == 'daily_plan' && openSess.sourceId == item.id) {
      return true;
    }
    final cleanDetails = item.details.trim();
    final cleanCategoryDetails = '${item.category}: ${item.details}'.trim();
    final cleanTitle = openSess.taskTitle.trim();
    return cleanDetails.isNotEmpty &&
        (cleanTitle == cleanDetails || cleanTitle == cleanCategoryDetails);
  }

  Future<void> _saveClosure() async {
    final sum = _summary;
    if (sum == null || _saving) return;

    final openSess = widget.focusController?.activeSession ?? sum.activeFocusSession;
    final movingLinked = <DailyClosureIncompleteItemModel>[];
    for (final item in sum.incompleteItems) {
      final d = _decisions[item.id];
      final moving = d != null && (d.action == 'tomorrow' || d.action == 'later');
      if (moving && _isLinkedToOpenSession(item, openSess)) {
        movingLinked.add(item);
      }
    }
    if (movingLinked.isNotEmpty) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('تنبيه قبل نقل المهمة'),
          content: Text(
            'المهمة (${movingLinked.map((e) => e.details).join('، ')}) مرتبطة بجلسة تركيز مفتوحة حاليًا. '
            'لو نقلتها ليوم تاني، جلسة التركيز الحالية هتفضل شغالة ومش هتتوقف.\n\n'
            'تحب تكمل نقل المهمة؟',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('نعم، انقل المهمة'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final decList = <Map<String, dynamic>>[];
      for (final item in sum.incompleteItems) {
        final d = _decisions[item.id];
        if (d == null) continue;
        decList.add({
          'item_id': item.id,
          'action': d.action,
          if (d.targetDate != null) 'target_date': d.targetDate,
          'move_reminder': d.moveReminder,
        });
      }
      final prios = <Map<String, dynamic>>[];
      for (final p in _tomorrowPriorities.take(3)) {
        final txt = p.ctrl.text.trim();
        if (txt.isEmpty) continue;
        prios.add({
          if (p.id != null) 'id': p.id,
          'category': p.category,
          'details': txt,
        });
      }
      final updated = await widget.apiClient.saveDailyClosure(
        userId: widget.userId,
        planDate: widget.planDate,
        decisions: decList,
        tomorrowPriorities: prios,
        note: _noteCtrl.text.trim(),
        timezoneOffsetMinutes: DateTime.now().timeZoneOffset.inMinutes,
      );
      if (!mounted) return;
      setState(() {
        _summary = updated;
        _saving = false;
      });
      widget.onSaved();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم حفظ خطة الغد وإقفال اليوم ✅')),
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = friendlyUiError(e, fallback: 'تعذر حفظ خطة الغد، حاول مرة أخرى.');
        });
      }
    }
  }

  Widget _buildActiveSessionBanner(
    BuildContext context,
    FocusSessionModel openSess,
  ) {
    final pal = AppTheme.of(context);
    final controllerMatches =
        widget.focusController?.activeSession?.id == openSess.id;
    Widget buildRow(int liveSecs) {
      final isExpired =
          openSess.expiredWhileAway || (openSess.status == 'active' && liveSecs <= 0);
      final isPaused = openSess.status == 'paused' && !isExpired;
      final mm = (liveSecs ~/ 60).toString().padLeft(2, '0');
      final ss = (liveSecs % 60).toString().padLeft(2, '0');
      final accent = isExpired ? pal.amberGlow : (isPaused ? pal.coral : pal.teal);
      final statusLine = isExpired
          ? 'جلسة منتهية وتنتظر تأكيدك (لم تُحتسب مكتملة)'
          : (isPaused
              ? 'جلسة متوقفة مؤقتًا: 1 — متبقي $mm:$ss'
              : 'جلسة جارية: 1 — متبقي $mm:$ss');
      return Container(
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
        decoration: BoxDecoration(
          color: accent.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: accent.withValues(alpha: 0.35)),
        ),
        child: Row(
          children: [
            Icon(
              isExpired
                  ? Icons.hourglass_bottom_rounded
                  : (isPaused
                      ? Icons.pause_circle_outline_rounded
                      : Icons.timer_outlined),
              size: 18,
              color: accent,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    statusLine,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: pal.textPrimary,
                    ),
                  ),
                  Text(
                    openSess.taskTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: pal.textMuted,
                    ),
                  ),
                ],
              ),
            ),
            if (widget.onOpenFocusSession != null) ...[
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: widget.onOpenFocusSession,
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  side: BorderSide(color: accent.withValues(alpha: 0.6)),
                ),
                child: const Text('ارجع للجلسة', style: TextStyle(fontSize: 12)),
              ),
            ],
          ],
        ),
      );
    }

    if (controllerMatches && widget.focusController != null) {
      return ValueListenableBuilder<int>(
        valueListenable: widget.focusController!.remainingSecondsNotifier,
        builder: (context, secs, _) => buildRow(secs),
      );
    }
    return buildRow(openSess.computeLiveRemainingSeconds());
  }

  @override
  Widget build(BuildContext context) {
    final pal = AppTheme.of(context);
    final sum = _summary;
    return ListenableBuilder(
      listenable: widget.focusController ?? Listenable.merge(const []),
      builder: (context, _) {
        final ctrlSess = widget.focusController?.activeSession;
        final openSess = ctrlSess ?? sum?.activeFocusSession;
        final hasLiveSession = openSess != null &&
            (openSess.status == 'active' || openSess.status == 'paused');
        return Card(
          color: pal.cardSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(color: pal.primary.withValues(alpha: 0.35)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.nights_stay_outlined, color: pal.primary, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'اقفل اليوم بهدوء',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: pal.textPrimary,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'إغلاق اقفل اليوم',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.close_rounded, size: 19),
                      onPressed: widget.onClose,
                    ),
                  ],
                ),
                Text(
                  'أداة اختيارية لتنظيم مهام الغد من بياناتك الفعلية بدون أي ضغط أو تقييم.',
                  style: TextStyle(fontSize: 12, color: pal.textMuted),
                ),
                const SizedBox(height: 12),
                if (_loading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 20),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_error != null && sum == null)
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: pal.cardElevated,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      children: [
                        Text(_error!, style: const TextStyle(color: AppTheme.danger)),
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: _load,
                          icon: const Icon(Icons.refresh_rounded, size: 16),
                          label: const Text('إعادة المحاولة'),
                        ),
                      ],
                    ),
                  )
                else if (sum != null && !sum.hasSufficientData && !hasLiveSession)
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: pal.cardElevated,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: pal.borderSubtle),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'مفيش مهام أو جلسات تركيز مسجلة لليوم ده لسه — تحب تضيف مهمة أو تبدأ جلسة؟',
                          style: TextStyle(
                            fontSize: 13,
                            color: pal.textPrimary,
                            height: 1.45,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            FilledButton.tonalIcon(
                              onPressed: widget.onAddTaskSuggested,
                              icon: const Icon(Icons.add_task_rounded, size: 16),
                              label: const Text('إضافة مهمة لليوم'),
                            ),
                            OutlinedButton.icon(
                              onPressed: widget.onStartFocusSuggested,
                              icon: const Icon(Icons.timer_outlined, size: 16),
                              label: const Text('ابدأ جلسة تركيز'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  )
                else if (sum != null) ...[
                  if (sum.existingClosure != null)
                    Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: pal.teal.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        'تم حفظ إقفال سابق لهذا اليوم — يمكنك مراجعته أو تعديله بدون إنشاء مهام مكررة.',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: pal.teal,
                        ),
                      ),
                    ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _SummaryMetricPill(
                        label: 'المهام المكتملة',
                        value: '${sum.completedCount}',
                        color: pal.teal,
                      ),
                      _SummaryMetricPill(
                        label: 'غير المكتملة',
                        value: '${sum.incompleteCount}',
                        color: pal.amberGlow,
                      ),
                      if (sum.focusSessionsCount == 0)
                        _SummaryMetricPill(
                          label: 'جلسات التركيز',
                          value: 'مفيش جلسات مكتملة لسه',
                          color: pal.textMuted,
                        )
                      else
                        _SummaryMetricPill(
                          label: 'جلسات التركيز',
                          value:
                              '${sum.focusSessionsCount} (${sum.focusMinutesTotal > 0 ? '${sum.focusMinutesTotal} د' : 'أقل من دقيقة'})',
                          color: pal.primary,
                        ),
                    ],
                  ),
                  if (hasLiveSession) _buildActiveSessionBanner(context, openSess),
                  if (sum.incompleteItems.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Text(
                      'اختار مصير المهام غير المكتملة (لن يتغير شيء قبل «حفظ خطة الغد»):',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: pal.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    for (final item in sum.incompleteItems) ...[
                      Builder(
                        builder: (_) {
                          final dec = _decisions[item.id] ?? _DraftDecision();
                          final moving =
                              dec.action == 'tomorrow' || dec.action == 'later';
                          final linkedToOpen = _isLinkedToOpenSession(item, openSess);
                          return Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: pal.cardElevated,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: pal.borderSubtle),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  '${item.category}: ${item.details}',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: pal.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: [
                                    ChoiceChip(
                                      label: const Text('تركها كما هي',
                                          style: TextStyle(fontSize: 11.5)),
                                      selected: dec.action == 'keep',
                                      onSelected: (_) =>
                                          _setDecisionAction(item, 'keep'),
                                    ),
                                    ChoiceChip(
                                      label: const Text('نقل للغد',
                                          style: TextStyle(fontSize: 11.5)),
                                      selected: dec.action == 'tomorrow',
                                      onSelected: (_) =>
                                          _setDecisionAction(item, 'tomorrow'),
                                    ),
                                    ChoiceChip(
                                      label: Text(
                                        dec.action == 'later' &&
                                                dec.targetDate != null
                                            ? 'تأجيل (${dec.targetDate})'
                                            : 'تأجيل لتاريخ آخر',
                                        style: const TextStyle(fontSize: 11.5),
                                      ),
                                      selected: dec.action == 'later',
                                      onSelected: (_) => _pickLaterDate(item),
                                    ),
                                  ],
                                ),
                                if (linkedToOpen && moving) ...[
                                  const SizedBox(height: 8),
                                  Container(
                                    padding: const EdgeInsets.all(8),
                                    decoration: BoxDecoration(
                                      color: pal.coral.withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: pal.coral.withValues(alpha: 0.45),
                                      ),
                                    ),
                                    child: Text(
                                      'تنبيه: هذه المهمة مرتبطة بجلسة تركيز مفتوحة حاليًا — الحفظ سيطلب تأكيدك أولًا ولن يوقف الجلسة.',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                        color: pal.textPrimary,
                                      ),
                                    ),
                                  ),
                                ],
                                if (item.hasLinkedReminder && moving) ...[
                                  const SizedBox(height: 8),
                                  Container(
                                    padding: const EdgeInsets.all(8),
                                    decoration: BoxDecoration(
                                      color: pal.amberGlow.withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: pal.amberGlow.withValues(alpha: 0.4),
                                      ),
                                    ),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'هذه المهمة مربوطة بتذكير (${item.remindAtTime ?? ''}) — تحب تغيّر موعد التذكير معها لليوم الجديد؟',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w700,
                                            color: pal.textPrimary,
                                          ),
                                        ),
                                        const SizedBox(height: 6),
                                        Wrap(
                                          spacing: 6,
                                          children: [
                                            ChoiceChip(
                                              label: const Text(
                                                'لا، اترك التذكير في موعده',
                                                style: TextStyle(fontSize: 11),
                                              ),
                                              selected: !dec.moveReminder,
                                              onSelected: (_) => setState(
                                                  () => dec.moveReminder = false),
                                            ),
                                            ChoiceChip(
                                              label: const Text(
                                                'نعم، انقل موعد التذكير مع المهمة',
                                                style: TextStyle(fontSize: 11),
                                              ),
                                              selected: dec.moveReminder,
                                              onSelected: (_) => setState(
                                                  () => dec.moveReminder = true),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          );
                        },
                      ),
                    ],
                  ],
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'أولويات الغد (${_tomorrowPriorities.length} من 3 كحد أقصى):',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: pal.textPrimary,
                          ),
                        ),
                      ),
                      TextButton.icon(
                        onPressed:
                            _tomorrowPriorities.length >= 3 ? null : _addCustomPriority,
                        icon: const Icon(Icons.add_rounded, size: 16),
                        label: const Text('أولوية للغد'),
                      ),
                    ],
                  ),
                  for (int i = 0; i < _tomorrowPriorities.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _tomorrowPriorities[i].ctrl,
                              decoration: InputDecoration(
                                isDense: true,
                                labelText: 'أولوية ${i + 1}',
                              ),
                            ),
                          ),
                          if (i > 0)
                            IconButton(
                              tooltip: 'تقديم للأعلى',
                              visualDensity: VisualDensity.compact,
                              icon: const Icon(Icons.arrow_upward_rounded, size: 16),
                              onPressed: () => _movePriority(i, -1),
                            ),
                          if (i < _tomorrowPriorities.length - 1)
                            IconButton(
                              tooltip: 'تأخير للأسفل',
                              visualDensity: VisualDensity.compact,
                              icon: const Icon(Icons.arrow_downward_rounded, size: 16),
                              onPressed: () => _movePriority(i, 1),
                            ),
                          IconButton(
                            tooltip: 'إزالة من أولويات الغد',
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.close_rounded,
                                size: 16, color: AppTheme.danger),
                            onPressed: () => _removePriority(i),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _noteCtrl,
                    maxLines: 2,
                    minLines: 1,
                    decoration: const InputDecoration(
                      isDense: true,
                      labelText: 'ملاحظة قصيرة للغد (اختياري)',
                      hintText: 'مثال: نبدأ بمهمة الفيزياء أول الصبح...',
                    ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _error!,
                      style: const TextStyle(color: AppTheme.danger, fontSize: 12),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      FilledButton.icon(
                        onPressed: _saving ? null : _saveClosure,
                        icon: const Icon(Icons.check_circle_outline_rounded, size: 17),
                        label: Text(_saving ? 'جاري الحفظ...' : 'حفظ خطة الغد'),
                      ),
                      TextButton(
                        onPressed: _saving ? null : widget.onClose,
                        child: const Text('إغلاق'),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _SummaryMetricPill extends StatelessWidget {
  final String label;
  final String value;
  final Color color;

  const _SummaryMetricPill({
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: '$label: $value',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          '$label: $value',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
      ),
    );
  }
}
