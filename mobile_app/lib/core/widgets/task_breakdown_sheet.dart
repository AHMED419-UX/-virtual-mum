import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../models/models.dart';
import '../theme/app_theme.dart';

/// Opens a tight content-sized editable 2-3 step breakdown modal (Dialog on desktop, tight BottomSheet on mobile).
/// Nothing is saved until the user taps «اعتماد الخطوات».
Future<void> showTaskBreakdownEditor({
  required BuildContext context,
  required VirtualMumApiClient apiClient,
  required String userId,
  required String taskTitle,
  String sourceType = 'chat',
  String? sourceId,
  List<TaskStepModel> initialSteps = const [],
  required Future<void> Function(List<TaskStepModel> approvedSteps) onApprove,
}) async {
  final mq = MediaQuery.of(context);
  final isWide = mq.size.width >= 700;
  final maxH = (mq.size.height * 0.80).clamp(280.0, 620.0);
  final pal = AppTheme.of(context);

  final body = _TaskBreakdownSheetBody(
    apiClient: apiClient,
    userId: userId,
    taskTitle: taskTitle,
    sourceType: sourceType,
    sourceId: sourceId,
    initialSteps: initialSteps,
    onApprove: onApprove,
  );

  if (isWide) {
    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => Dialog(
        backgroundColor: pal.surfaceElevated,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 560, maxHeight: maxH),
          child: body,
        ),
      ),
    );
    return;
  }

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: pal.surfaceElevated,
    constraints: BoxConstraints(maxWidth: 600, maxHeight: maxH),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
      child: body,
    ),
  );
}

class _DraftStepRow {
  final String id;
  final TextEditingController ctrl;
  bool isDone;

  _DraftStepRow({
    required this.id,
    required String title,
    this.isDone = false,
  }) : ctrl = TextEditingController(text: title);

  void dispose() => ctrl.dispose();
}

class _TaskBreakdownSheetBody extends StatefulWidget {
  final VirtualMumApiClient apiClient;
  final String userId;
  final String taskTitle;
  final String sourceType;
  final String? sourceId;
  final List<TaskStepModel> initialSteps;
  final Future<void> Function(List<TaskStepModel> approvedSteps) onApprove;

  const _TaskBreakdownSheetBody({
    required this.apiClient,
    required this.userId,
    required this.taskTitle,
    required this.sourceType,
    this.sourceId,
    this.initialSteps = const [],
    required this.onApprove,
  });

  @override
  State<_TaskBreakdownSheetBody> createState() =>
      _TaskBreakdownSheetBodyState();
}

class _TaskBreakdownSheetBodyState extends State<_TaskBreakdownSheetBody> {
  final List<_DraftStepRow> _rows = [];
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.initialSteps.isNotEmpty) {
      for (final s in widget.initialSteps) {
        _rows.add(_DraftStepRow(id: s.id, title: s.title, isDone: s.isDone));
      }
      _loading = false;
    } else {
      _loadSuggestion();
    }
  }

  @override
  void dispose() {
    for (final r in _rows) {
      r.dispose();
    }
    super.dispose();
  }

  Future<void> _loadSuggestion() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final suggested = await widget.apiClient.suggestTaskBreakdown(
        userId: widget.userId,
        taskTitle: widget.taskTitle,
        sourceType: widget.sourceType,
        sourceId: widget.sourceId,
      );
      if (!mounted) return;
      for (final r in _rows) {
        r.dispose();
      }
      _rows.clear();
      for (final s in suggested) {
        _rows.add(_DraftStepRow(id: s.id, title: s.title, isDone: s.isDone));
      }
      setState(() => _loading = false);
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = friendlyUiError(e, fallback: 'تعذر اقتراح خطوات الآن.');
        });
      }
    }
  }

  void _addStep() {
    if (_rows.length >= 6) return;
    setState(() {
      _rows.add(
        _DraftStepRow(
          id: 'step-${DateTime.now().microsecondsSinceEpoch}',
          title: '',
        ),
      );
    });
  }

  void _removeStep(int idx) {
    if (_rows.length <= 1) return;
    setState(() {
      final removed = _rows.removeAt(idx);
      removed.dispose();
    });
  }

  void _moveStep(int idx, int delta) {
    final target = idx + delta;
    if (target < 0 || target >= _rows.length) return;
    setState(() {
      final item = _rows.removeAt(idx);
      _rows.insert(target, item);
    });
  }

  Future<void> _approve() async {
    final approved = <TaskStepModel>[];
    for (final r in _rows) {
      final t = r.ctrl.text.trim();
      if (t.isEmpty) continue;
      approved.add(
        TaskStepModel(
          id: r.id,
          title: t,
          isDone: r.isDone,
          position: approved.length,
        ),
      );
    }
    if (approved.isEmpty) {
      setState(() => _error = 'اكتب خطوة واحدة على الأقل قبل الاعتماد.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onApprove(approved);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error =
              friendlyUiError(e, fallback: 'تعذر حفظ الخطوات، حاول مرة أخرى.');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final pal = AppTheme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Fixed compact top header — consistent top spacing, never oversized white void
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Icon(Icons.splitscreen_rounded, color: pal.primary, size: 19),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'قسّم المهمة لخطوات',
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        color: pal.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'إغلاق',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.close_rounded, size: 19),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              Text(
                widget.taskTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: pal.primary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'عدّل أو رتّب الخطوات براحتك — لن يتم الحفظ قبل «اعتماد الخطوات».',
                style: TextStyle(fontSize: 11.5, color: pal.textMuted),
              ),
            ],
          ),
        ),
        Divider(height: 1, color: pal.borderSubtle),
        // Content-hugging scrollable middle bounded by parent maxHeight
        Flexible(
          fit: FlexFit.loose,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_loading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 18),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_error != null && _rows.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: pal.cardElevated,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!,
                            style: const TextStyle(color: AppTheme.danger)),
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: _loadSuggestion,
                          icon: const Icon(Icons.refresh_rounded, size: 16),
                          label: const Text('إعادة المحاولة'),
                        ),
                      ],
                    ),
                  )
                else ...[
                  for (int i = 0; i < _rows.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
                        decoration: BoxDecoration(
                          color: pal.cardElevated,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: pal.borderSubtle),
                        ),
                        child: Row(
                          children: [
                            Text(
                              '${i + 1}.',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 13,
                                color: pal.primary,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextField(
                                controller: _rows[i].ctrl,
                                minLines: 1,
                                maxLines: 2,
                                style: const TextStyle(fontSize: 13),
                                decoration: const InputDecoration(
                                  isDense: true,
                                  contentPadding:
                                      EdgeInsets.symmetric(vertical: 4),
                                  hintText: 'اكتب خطوة قصيرة ومحددة...',
                                  border: InputBorder.none,
                                ),
                              ),
                            ),
                            if (i > 0)
                              IconButton(
                                tooltip: 'تحريك للأعلى',
                                visualDensity: VisualDensity.compact,
                                icon: const Icon(Icons.arrow_upward_rounded,
                                    size: 16),
                                onPressed: () => _moveStep(i, -1),
                              ),
                            if (i < _rows.length - 1)
                              IconButton(
                                tooltip: 'تحريك للأسفل',
                                visualDensity: VisualDensity.compact,
                                icon: const Icon(Icons.arrow_downward_rounded,
                                    size: 16),
                                onPressed: () => _moveStep(i, 1),
                              ),
                            if (_rows.length > 1)
                              IconButton(
                                tooltip: 'حذف الخطوة',
                                visualDensity: VisualDensity.compact,
                                icon: const Icon(
                                  Icons.delete_outline_rounded,
                                  size: 17,
                                  color: AppTheme.danger,
                                ),
                                onPressed: () => _removeStep(i),
                              ),
                          ],
                        ),
                      ),
                    ),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton.icon(
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: _rows.length >= 6 ? null : _addStep,
                      icon: const Icon(Icons.add_rounded, size: 16),
                      label: const Text('إضافة خطوة',
                          style: TextStyle(fontSize: 12.5)),
                    ),
                  ),
                ],
                if (_error != null && _rows.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    _error!,
                    style:
                        const TextStyle(color: AppTheme.danger, fontSize: 12),
                  ),
                ],
              ],
            ),
          ),
        ),
        // Pinned sticky footer — always visible regardless of step count
        Divider(height: 1, color: pal.borderSubtle),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: Row(
            children: [
              Expanded(
                child: TextButton(
                  onPressed: _saving ? null : () => Navigator.of(context).pop(),
                  child: const Text('إلغاء'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: FilledButton.icon(
                  onPressed: (_loading || _saving) ? null : _approve,
                  icon: const Icon(Icons.check_rounded, size: 18),
                  label: Text(_saving ? 'جاري الاعتماد...' : 'اعتماد الخطوات'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Compact inline progress badge + step toggles (`2 من 3`) that never auto-completes parent task.
class TaskStepsChecklistWidget extends StatelessWidget {
  final List<TaskStepModel> steps;
  final bool busy;
  final void Function(int index, bool nextDone)? onToggleStep;
  final VoidCallback? onEditSteps;

  const TaskStepsChecklistWidget({
    super.key,
    required this.steps,
    this.busy = false,
    this.onToggleStep,
    this.onEditSteps,
  });

  @override
  Widget build(BuildContext context) {
    if (steps.isEmpty) return const SizedBox.shrink();
    final pal = AppTheme.of(context);
    final doneCount = steps.where((s) => s.isDone).length;
    final progressLabel = '$doneCount من ${steps.length}';
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: pal.surfaceElevated.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: pal.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Semantics(
                container: true,
                excludeSemantics: true,
                label: 'تقدم الخطوات: $progressLabel',
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: (doneCount == steps.length ? pal.teal : pal.primary)
                        .withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    progressLabel,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color:
                          doneCount == steps.length ? pal.teal : pal.primary,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'خطوات المهمة',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: pal.textMuted,
                  ),
                ),
              ),
              if (onEditSteps != null)
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                  ),
                  onPressed: busy ? null : onEditSteps,
                  child:
                      const Text('تعديل', style: TextStyle(fontSize: 11.5)),
                ),
            ],
          ),
          const SizedBox(height: 4),
          for (int i = 0; i < steps.length; i++)
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: (busy || onToggleStep == null)
                  ? null
                  : () => onToggleStep!(i, !steps[i].isDone),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    Checkbox(
                      value: steps[i].isDone,
                      visualDensity: VisualDensity.compact,
                      activeColor: pal.teal,
                      onChanged: (busy || onToggleStep == null)
                          ? null
                          : (v) => onToggleStep!(i, v ?? false),
                    ),
                    Expanded(
                      child: Text(
                        steps[i].title,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: steps[i].isDone
                              ? pal.textMuted
                              : pal.textPrimary,
                          decoration: steps[i].isDone
                              ? TextDecoration.lineThrough
                              : null,
                        ),
                      ),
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

/// Asks user explicitly whether to mark parent task done after finishing all steps.
Future<bool> askCompleteParentTaskAfterAllSteps(
  BuildContext context,
  String taskTitle,
) async {
  final res = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('اكتملت جميع الخطوات ✨'),
      content: Text(
        'خلصت كل الخطوات لمهمة «$taskTitle»!\nتحب نعلّم المهمة الأصلية كمكتملة؟',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('لا، خليها مفتوحة'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('أيوه، تمت ✅'),
        ),
      ],
    ),
  );
  return res == true;
}
