import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/api_client.dart';
import '../models/models.dart';
import '../services/notification_service.dart';
import '../theme/app_theme.dart';

/// Persistent timestamp-based controller for the user's single active Focus Session.
class FocusSessionController extends ChangeNotifier {
  final VirtualMumApiClient apiClient;
  final String userId;
  final Future<void> Function(String sourceType, String? sourceId)?
      onConfirmLinkedTaskDone;

  FocusSessionModel? _activeSession;
  bool _busy = false;
  int _displaySeconds = 0;
  final ValueNotifier<int> remainingSecondsNotifier = ValueNotifier<int>(0);
  Timer? _ticker;
  bool _disposed = false;
  bool _restoredFromStorage = false;
  bool _checkpointQuestionSkipped = false;

  FocusSessionController({
    required this.apiClient,
    required this.userId,
    this.onConfirmLinkedTaskDone,
  });

  FocusSessionModel? get activeSession => _activeSession;
  bool get busy => _busy;
  int get displaySeconds => _displaySeconds;
  bool get checkpointQuestionSkipped => _checkpointQuestionSkipped;
  bool get hasActiveOrPaused =>
      _activeSession != null &&
      (_activeSession!.status == 'active' || _activeSession!.status == 'paused');

  bool get shouldShowResumeCard {
    final sess = _activeSession;
    if (sess == null || !hasActiveOrPaused) return false;
    if (sess.resumeDismissed || sess.linkedTaskDone) return false;
    final isExpired = sess.status == 'active' && _displaySeconds <= 0;
    return _restoredFromStorage ||
        sess.status == 'paused' ||
        sess.expiredWhileAway ||
        isExpired;
  }

  String get _cacheKey => 'active_focus_session_$userId';

  Future<void> restore({bool fromResumeLifecycle = false}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final cachedRaw = prefs.getString(_cacheKey);
      if (cachedRaw != null && cachedRaw.isNotEmpty) {
        final decoded = FocusSessionModel.fromJson(
          Map<String, dynamic>.from(jsonDecode(cachedRaw) as Map),
        );
        if (decoded.status == 'active' || decoded.status == 'paused') {
          if (!fromResumeLifecycle &&
              !decoded.resumeDismissed &&
              !decoded.linkedTaskDone) {
            _restoredFromStorage = true;
          }
          await _setActive(decoded, persistCache: false);
        }
      }
    } catch (_) {}

    try {
      final remote = await apiClient.getActiveFocusSession(userId);
      if (_disposed) return;
      if (remote != null) {
        if (!remote.resumeDismissed && !remote.linkedTaskDone) {
          if (!fromResumeLifecycle ||
              remote.expiredWhileAway ||
              remote.remainingSeconds <= 0) {
            _restoredFromStorage = true;
          }
        }
        // Never auto-resume or re-schedule notifications on restore().
        await _setActive(remote);
      } else if (_activeSession != null) {
        _restoredFromStorage = false;
        await _clearActive();
      }
    } catch (_) {
      // Keep local cached session alive when temporarily offline.
    }
  }

  /// Sync immediately when mobile screen unlocks or browser tab regains focus.
  Future<void> onAppResumed() async {
    if (_disposed) return;
    if (_activeSession != null) {
      _recomputeDisplay();
      _syncTicker();
      if (!_disposed) notifyListeners();
    }
    await restore(fromResumeLifecycle: true);
  }

  Future<void> _setActive(
    FocusSessionModel session, {
    bool persistCache = true,
  }) async {
    _activeSession = session;
    _recomputeDisplay();
    _syncTicker();
    if (persistCache) {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_cacheKey, jsonEncode(session.toJson()));
      } catch (_) {}
    }
    if (!_disposed) notifyListeners();
  }

  Future<void> _clearActive() async {
    _ticker?.cancel();
    _ticker = null;
    _activeSession = null;
    _displaySeconds = 0;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_cacheKey);
    } catch (_) {}
    if (!_disposed) notifyListeners();
  }

  void _recomputeDisplay() {
    if (_activeSession == null) {
      _displaySeconds = 0;
      remainingSecondsNotifier.value = 0;
      return;
    }
    _displaySeconds = _activeSession!.computeLiveRemainingSeconds();
    remainingSecondsNotifier.value = _displaySeconds;
  }

  void _syncTicker() {
    _ticker?.cancel();
    _ticker = null;
    if (_activeSession == null ||
        _activeSession!.status != 'active' ||
        _displaySeconds <= 0) {
      return;
    }
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_disposed || _activeSession == null) return;
      final nextSec = _activeSession!.computeLiveRemainingSeconds();
      if (nextSec != _displaySeconds) {
        _displaySeconds = nextSec;
        remainingSecondsNotifier.value = nextSec;
      }
      if (nextSec <= 0) {
        _ticker?.cancel();
        _ticker = null;
        if (!_disposed) notifyListeners();
      }
    });
  }

  Future<FocusSessionModel?> startSession({
    required String taskTitle,
    required int durationMinutes,
    String sourceType = 'chat',
    String? sourceId,
    String? stepText,
  }) async {
    if (hasActiveOrPaused) {
      return null;
    }
    _busy = true;
    if (!_disposed) notifyListeners();
    try {
      final created = await apiClient.startFocusSession(
        userId: userId,
        taskTitle: taskTitle,
        sourceType: sourceType,
        sourceId: sourceId,
        stepText: stepText,
        durationMinutes: durationMinutes,
      );
      _restoredFromStorage = false;
      _checkpointQuestionSkipped = false;
      await _setActive(created);
      final targetDt = DateTime.tryParse(created.targetEndsAt);
      if (targetDt != null) {
        await NotificationService.instance.scheduleReminder(
          reminderId: 'focus-${created.id}',
          title: 'انتهت جلسة التركيز: ${created.taskTitle}',
          dueAt: targetDt.toLocal(),
          notes: 'طمنّي عملت إيه في الخطوة؟',
        );
      }
      return created;
    } on ApiException catch (e) {
      if (e.statusCode == 409) {
        await restore();
        return null;
      }
      rethrow;
    } finally {
      _busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> pause() async {
    final cur = _activeSession;
    if (cur == null || cur.status != 'active' || _busy) return;
    _busy = true;
    if (!_disposed) notifyListeners();
    try {
      final updated = await apiClient.updateFocusSession(
        sessionId: cur.id,
        action: 'pause',
      );
      await NotificationService.instance.cancelReminder('focus-${cur.id}');
      await _setActive(updated);
    } finally {
      _busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> resume({bool fromUserClick = true}) async {
    final cur = _activeSession;
    if (cur == null || cur.status != 'paused' || _busy) return;
    _busy = true;
    if (!_disposed) notifyListeners();
    try {
      final updated = await apiClient.updateFocusSession(
        sessionId: cur.id,
        action: 'resume',
      );
      if (fromUserClick) {
        _restoredFromStorage = false;
      }
      await _setActive(updated);
      final targetDt = DateTime.tryParse(updated.targetEndsAt);
      if (targetDt != null) {
        await NotificationService.instance.scheduleReminder(
          reminderId: 'focus-${updated.id}',
          title: 'انتهت جلسة التركيز: ${updated.taskTitle}',
          dueAt: targetDt.toLocal(),
        );
      }
    } finally {
      _busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> saveCheckpoint(String note) async {
    final cur = _activeSession;
    final clean = note.trim();
    if (cur == null || clean.isEmpty || _busy) return;
    _busy = true;
    if (!_disposed) notifyListeners();
    try {
      final updated = await apiClient.updateFocusSession(
        sessionId: cur.id,
        action: 'save_checkpoint',
        whereLeftOff: clean,
      );
      await _setActive(updated);
    } finally {
      _busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  void skipCheckpointPrompt() {
    _checkpointQuestionSkipped = true;
    if (!_disposed) notifyListeners();
  }

  void markResumePromptHandled() {
    _restoredFromStorage = false;
    if (!_disposed) notifyListeners();
  }

  Future<void> dismissResumeCard() async {
    final cur = _activeSession;
    if (cur == null || _busy) return;
    _busy = true;
    if (!_disposed) notifyListeners();
    try {
      final updated = await apiClient.updateFocusSession(
        sessionId: cur.id,
        action: 'dismiss_resume',
      );
      _restoredFromStorage = false;
      await _setActive(updated);
    } finally {
      _busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<FocusSessionModel?> restartSession({
    int? durationMinutes,
    String? stepText,
  }) async {
    final cur = _activeSession;
    if (cur == null || _busy) return null;
    _busy = true;
    if (!_disposed) notifyListeners();
    try {
      await NotificationService.instance.cancelReminder('focus-${cur.id}');
      final fresh = await apiClient.updateFocusSession(
        sessionId: cur.id,
        action: 'restart',
        durationMinutes: durationMinutes ?? cur.durationMinutes,
        stepText: stepText ?? cur.stepText,
      );
      _restoredFromStorage = false;
      _checkpointQuestionSkipped = false;
      await _setActive(fresh);
      final targetDt = DateTime.tryParse(fresh.targetEndsAt);
      if (targetDt != null) {
        await NotificationService.instance.scheduleReminder(
          reminderId: 'focus-${fresh.id}',
          title: 'انتهت جلسة التركيز: ${fresh.taskTitle}',
          dueAt: targetDt.toLocal(),
        );
      }
      return fresh;
    } finally {
      _busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<FocusSessionModel?> finish(String outcome) async {
    final cur = _activeSession;
    if (cur == null || _busy) return null;
    _busy = true;
    if (!_disposed) notifyListeners();
    try {
      final finished = await apiClient.updateFocusSession(
        sessionId: cur.id,
        action: 'finish',
        outcome: outcome,
      );
      await NotificationService.instance.cancelReminder('focus-${cur.id}');
      _restoredFromStorage = false;
      _checkpointQuestionSkipped = false;
      await _clearActive();
      return finished;
    } finally {
      _busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _ticker?.cancel();
    super.dispose();
  }
}

/// Persistent non-intrusive bar shown across tabs while a Focus Session is active, paused, or ready for check-in.
class FocusActiveBanner extends StatelessWidget {
  final FocusSessionController controller;
  final VoidCallback onOpenSheet;

  const FocusActiveBanner({
    super.key,
    required this.controller,
    required this.onOpenSheet,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final sess = controller.activeSession;
        if (sess == null ||
            sess.resumeDismissed ||
            sess.linkedTaskDone ||
            controller.shouldShowResumeCard) {
          return const SizedBox.shrink();
        }
        final secs = controller.displaySeconds;
        final isPaused = sess.status == 'paused';
        final isFinished = secs <= 0 && !isPaused;
        final accent = isFinished
            ? AppTheme.amberGlow
            : (isPaused ? AppTheme.coral : AppTheme.teal);
        final statusText = isFinished
            ? 'انتهى الوقت — سجل النتيجة'
            : (isPaused ? 'موقوفة مؤقتًا' : 'جلسة تركيز شغالة');

        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 780),
            child: MergeSemantics(
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: onOpenSheet,
                child: Semantics(
                  label: 'فتح جلسة التركيز الحالية ${sess.taskTitle}',
                  child: Container(
                  width: double.infinity,
                  margin: const EdgeInsets.fromLTRB(16, 6, 16, 4),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: accent.withValues(alpha: 0.45)),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        isFinished
                            ? Icons.flag_circle_rounded
                            : (isPaused
                                ? Icons.pause_circle_rounded
                                : Icons.timer_rounded),
                        color: accent,
                        size: 19,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${sess.taskTitle} • $statusText',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.of(context).textPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (!isFinished)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 9, vertical: 3),
                          decoration: BoxDecoration(
                            color: AppTheme.of(context).surfaceElevated,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: ValueListenableBuilder<int>(
                            valueListenable: controller.remainingSecondsNotifier,
                            builder: (context, liveSecs, _) {
                              final mm = (liveSecs ~/ 60).toString().padLeft(2, '0');
                              final ss = (liveSecs % 60).toString().padLeft(2, '0');
                              return Text(
                                '$mm:$ss',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 12.5,
                                  color: accent,
                                ),
                              );
                            },
                          ),
                        ),
                      const SizedBox(width: 4),
                      Text(
                        isFinished ? 'سجّل' : 'التفاصيل',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: accent,
                        ),
                      ),
                      Icon(Icons.chevron_right_rounded,
                          size: 16, color: accent),
                    ],
                  ),
                ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Compact dismissible «كمّل من مكانك» recovery card rendered inside Chat & Daily Hub.
class ResumeFocusCard extends StatefulWidget {
  final FocusSessionController controller;
  final VoidCallback onOpenSheet;
  final EdgeInsetsGeometry margin;

  const ResumeFocusCard({
    super.key,
    required this.controller,
    required this.onOpenSheet,
    this.margin = const EdgeInsets.fromLTRB(16, 8, 16, 4),
  });

  @override
  State<ResumeFocusCard> createState() => _ResumeFocusCardState();
}

class _ResumeFocusCardState extends State<ResumeFocusCard> {
  final TextEditingController _checkpointCtrl = TextEditingController();
  bool _savingNote = false;
  bool _checkpointExpanded = false;
  String? _errorText;

  @override
  void dispose() {
    _checkpointCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveNote() async {
    final text = _checkpointCtrl.text.trim();
    if (text.isEmpty || _savingNote) return;
    setState(() {
      _savingNote = true;
      _errorText = null;
    });
    try {
      await widget.controller.saveCheckpoint(text);
      _checkpointCtrl.clear();
      if (mounted) {
        setState(() => _checkpointExpanded = false);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _errorText = friendlyUiError(e, fallback: 'تعذر حفظ النقطة.'));
      }
    } finally {
      if (mounted) setState(() => _savingNote = false);
    }
  }

  Future<void> _handleContinue(FocusSessionModel sess) async {
    setState(() => _errorText = null);
    try {
      if (sess.status == 'paused') {
        await widget.controller.resume(fromUserClick: true);
      } else {
        widget.controller.markResumePromptHandled();
      }
      if (mounted) widget.onOpenSheet();
    } catch (e) {
      if (mounted) {
        setState(() => _errorText = friendlyUiError(e, fallback: 'تعذر استكمال الجلسة.'));
      }
    }
  }

  Future<void> _handleRestart() async {
    setState(() => _errorText = null);
    try {
      await widget.controller.restartSession();
      if (mounted) widget.onOpenSheet();
    } catch (e) {
      if (mounted) {
        setState(() => _errorText = friendlyUiError(e, fallback: 'تعذر بدء جلسة جديدة.'));
      }
    }
  }

  Future<void> _handleDismiss() async {
    setState(() => _errorText = null);
    try {
      await widget.controller.dismissResumeCard();
    } catch (e) {
      if (mounted) {
        setState(() => _errorText = friendlyUiError(e, fallback: 'تعذر إغلاق البطاقة.'));
      }
    }
  }

  Future<void> _handleExpiredDone(FocusSessionModel sess) async {
    setState(() => _errorText = null);
    try {
      final finished = await widget.controller.finish('done');
      if (finished != null &&
          mounted &&
          sess.sourceId != null &&
          (sess.sourceType == 'daily_plan' || sess.sourceType == 'reminder') &&
          widget.controller.onConfirmLinkedTaskDone != null) {
        final confirmTask = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('تسجيل إنجاز المهمة'),
            content: Text(
              'عاش! سجّلنا نتيجة جلسة التركيز.\nتحب كمان نعلّم "${sess.taskTitle}" كمكتملة؟',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('لا، خليها مفتوحة'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('أيوه، تمت ✅'),
              ),
            ],
          ),
        );
        if (confirmTask == true) {
          await widget.controller.onConfirmLinkedTaskDone!(
            sess.sourceType,
            sess.sourceId,
          );
        }
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم تسجيل نتيجة الجلسة بنجاح ✅')),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _errorText = friendlyUiError(e, fallback: 'تعذر تسجيل النتيجة.'));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final pal = AppTheme.of(context);
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        if (!widget.controller.shouldShowResumeCard) {
          return const SizedBox.shrink();
        }
        final sess = widget.controller.activeSession!;
        return ValueListenableBuilder<int>(
          valueListenable: widget.controller.remainingSecondsNotifier,
          builder: (context, liveSecs, _) {
            final isExpired = sess.expiredWhileAway ||
                (sess.status == 'active' && liveSecs <= 0);
            final isPaused = sess.status == 'paused' && !isExpired;
            final mm = (liveSecs ~/ 60).toString().padLeft(2, '0');
            final ss = (liveSecs % 60).toString().padLeft(2, '0');
            final accent = isExpired
                ? pal.amberGlow
                : (isPaused ? pal.coral : pal.teal);
            final statusBadgeText = isExpired
                ? 'منتهية'
                : (isPaused ? 'متوقفة' : 'جارية');
            final canAddCheckpoint = !isExpired &&
                (sess.whereLeftOff ?? '').trim().isEmpty &&
                !widget.controller.checkpointQuestionSkipped;
            final showQuestion = canAddCheckpoint && _checkpointExpanded;
            final compactedMargin = widget.margin ==
                    const EdgeInsets.fromLTRB(16, 8, 16, 4)
                ? const EdgeInsets.fromLTRB(14, 6, 14, 2)
                : widget.margin;

            final card = Container(
              margin: compactedMargin,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: pal.cardElevated,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: accent.withValues(alpha: 0.45)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Icon(
                        isExpired
                            ? Icons.flag_circle_rounded
                            : Icons.play_circle_outline_rounded,
                        size: 16,
                        color: accent,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'كمّل من مكانك',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: pal.textPrimary,
                          ),
                        ),
                      ),
                      Semantics(
                        container: true,
                        excludeSemantics: true,
                        label: 'حالة الاستعادة: $statusBadgeText',
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            statusBadgeText,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: accent,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: pal.surfaceElevated,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: pal.borderSubtle),
                        ),
                        child: Text(
                          isExpired ? '00:00' : '$mm:$ss',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w900,
                            color: accent,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    sess.taskTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: pal.textPrimary,
                    ),
                  ),
                  if (isExpired) ...[
                    const SizedBox(height: 2),
                    Text(
                      'انتهى وقت الجلسة أثناء غيابك — هل خلصت المهمة؟',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: pal.amberGlow,
                      ),
                    ),
                  ] else if (sess.stepText != null &&
                      sess.stepText!.trim().isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      'الخطوة التالية: ${sess.stepText!.trim()}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: pal.textMuted,
                      ),
                    ),
                  ],
                  if ((sess.whereLeftOff ?? '').trim().isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      'فين وقفت: ${sess.whereLeftOff}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: pal.teal,
                      ),
                    ),
                  ],
                  if (showQuestion) ...[
                    const SizedBox(height: 6),
                    TextField(
                      controller: _checkpointCtrl,
                      maxLength: 200,
                      decoration: const InputDecoration(
                        isDense: true,
                        counterText: '',
                        labelText: 'فين وقفت؟ (اختياري)',
                        hintText: 'اكتب آخر نقطة وصلت لها لو حابب...',
                      ),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      children: [
                        FilledButton.tonal(
                          onPressed: _savingNote ? null : _saveNote,
                          style: FilledButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            minimumSize: const Size(0, 30),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          child: Text(
                            _savingNote ? 'جاري الحفظ...' : 'حفظ النقطة',
                            style: const TextStyle(fontSize: 11.5),
                          ),
                        ),
                        TextButton(
                          onPressed: () {
                            widget.controller.skipCheckpointPrompt();
                            setState(() => _checkpointExpanded = false);
                          },
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            minimumSize: const Size(0, 30),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          child: const Text('تخطي', style: TextStyle(fontSize: 11.5)),
                        ),
                      ],
                    ),
                  ],
                  if (_errorText != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      _errorText!,
                      style: const TextStyle(color: AppTheme.danger, fontSize: 11.5),
                    ),
                  ],
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (isExpired)
                        FilledButton.icon(
                          onPressed: widget.controller.busy
                              ? null
                              : () => _handleExpiredDone(sess),
                          style: FilledButton.styleFrom(
                            backgroundColor: pal.teal,
                            foregroundColor: Colors.white,
                            visualDensity: VisualDensity.compact,
                            minimumSize: const Size(0, 32),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          icon: const Icon(Icons.check_rounded, size: 15),
                          label: const Text('أيوه، خلصت ✅',
                              style: TextStyle(fontSize: 12)),
                        )
                      else
                        FilledButton.icon(
                          onPressed: widget.controller.busy
                              ? null
                              : () => _handleContinue(sess),
                          style: FilledButton.styleFrom(
                            backgroundColor: pal.primary,
                            foregroundColor: Colors.white,
                            visualDensity: VisualDensity.compact,
                            minimumSize: const Size(0, 32),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          icon: const Icon(Icons.play_arrow_rounded, size: 16),
                          label: const Text('كمّل الجلسة',
                              style: TextStyle(fontSize: 12)),
                        ),
                      if (canAddCheckpoint)
                        TextButton.icon(
                          onPressed: widget.controller.busy
                              ? null
                              : () => setState(
                                    () => _checkpointExpanded =
                                        !_checkpointExpanded,
                                  ),
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            minimumSize: const Size(0, 30),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          icon: Icon(
                            _checkpointExpanded
                                ? Icons.expand_less_rounded
                                : Icons.edit_note_rounded,
                            size: 15,
                          ),
                          label: const Text(
                            'فين وقفت؟',
                            style: TextStyle(fontSize: 11.5),
                          ),
                        ),
                      PopupMenuButton<String>(
                        tooltip: '',
                        enabled: !widget.controller.busy,
                        onSelected: (value) {
                          if (value == 'review') {
                            widget.onOpenSheet();
                          } else if (value == 'restart') {
                            _handleRestart();
                          } else if (value == 'dismiss') {
                            _handleDismiss();
                          }
                        },
                        itemBuilder: (ctx) => [
                          if (isExpired)
                            const PopupMenuItem<String>(
                              value: 'review',
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.tune_rounded, size: 16),
                                  SizedBox(width: 8),
                                  Text('محتاج وقت كمان / تفاصيل'),
                                ],
                              ),
                            ),
                          const PopupMenuItem<String>(
                            value: 'restart',
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.refresh_rounded, size: 16),
                                SizedBox(width: 8),
                                Text('ابدأ من جديد'),
                              ],
                            ),
                          ),
                          const PopupMenuItem<String>(
                            value: 'dismiss',
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.close_rounded, size: 16),
                                SizedBox(width: 8),
                                Text('إغلاق'),
                              ],
                            ),
                          ),
                        ],
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            border: Border.all(color: pal.borderSubtle),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.more_horiz_rounded,
                                  size: 15, color: pal.textMuted),
                              const SizedBox(width: 4),
                              Text(
                                'المزيد',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: pal.textMuted,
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
            );

            if (reduceMotion) return card;
            return TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 180),
              builder: (context, t, child) => Opacity(
                opacity: t,
                child: Transform.translate(
                  offset: Offset(0, (1 - t) * -6),
                  child: child,
                ),
              ),
              child: card,
            );
          },
        );
      },
    );
  }
}

/// Shared flow for «ساعدني أبدأ» across Chat, Daily Hub, and Reminders.
Future<void> showHelpMeStartSheet({
  required BuildContext context,
  required VirtualMumApiClient apiClient,
  required String userId,
  required FocusSessionController focusController,
  String? initialTaskTitle,
  String sourceType = 'chat',
  String? sourceId,
  StartSuggestionModel? preloadedSuggestion,
  int? initialSelectedMinutes,
  bool initialShrink = false,
  bool notificationsEnabled = false,
  Future<bool> Function()? onEnableNotificationsRequested,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppTheme.of(context).surfaceElevated,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => _HelpMeStartSheetBody(
      apiClient: apiClient,
      userId: userId,
      focusController: focusController,
      initialTaskTitle: initialTaskTitle,
      sourceType: sourceType,
      sourceId: sourceId,
      preloadedSuggestion: preloadedSuggestion,
      initialSelectedMinutes: initialSelectedMinutes,
      initialShrink: initialShrink,
      notificationsEnabled: notificationsEnabled,
      onEnableNotificationsRequested: onEnableNotificationsRequested,
    ),
  );
}

/// Shared modal for starting a Focus Session from any task/reminder or viewing/finishing an active one.
Future<void> showFocusSessionSheet({
  required BuildContext context,
  required FocusSessionController focusController,
  VirtualMumApiClient? apiClient,
  String? userId,
  String? initialTaskTitle,
  String sourceType = 'chat',
  String? sourceId,
  String? stepText,
  List<TaskStepModel> taskSteps = const [],
  int initialMinutes = 10,
  bool notificationsEnabled = false,
  Future<bool> Function()? onEnableNotificationsRequested,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppTheme.of(context).surfaceElevated,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => _FocusSessionSheetBody(
      focusController: focusController,
      apiClient: apiClient,
      userId: userId,
      initialTaskTitle: initialTaskTitle,
      sourceType: sourceType,
      sourceId: sourceId,
      stepText: stepText,
      taskSteps: taskSteps,
      initialMinutes: initialMinutes,
      notificationsEnabled: notificationsEnabled,
      onEnableNotificationsRequested: onEnableNotificationsRequested,
    ),
  );
}

class _HelpMeStartSheetBody extends StatefulWidget {
  final VirtualMumApiClient apiClient;
  final String userId;
  final FocusSessionController focusController;
  final String? initialTaskTitle;
  final String sourceType;
  final String? sourceId;
  final StartSuggestionModel? preloadedSuggestion;
  final int? initialSelectedMinutes;
  final bool initialShrink;
  final bool notificationsEnabled;
  final Future<bool> Function()? onEnableNotificationsRequested;

  const _HelpMeStartSheetBody({
    required this.apiClient,
    required this.userId,
    required this.focusController,
    this.initialTaskTitle,
    required this.sourceType,
    this.sourceId,
    this.preloadedSuggestion,
    this.initialSelectedMinutes,
    required this.initialShrink,
    required this.notificationsEnabled,
    this.onEnableNotificationsRequested,
  });

  @override
  State<_HelpMeStartSheetBody> createState() => _HelpMeStartSheetBodyState();
}

class _HelpMeStartSheetBodyState extends State<_HelpMeStartSheetBody> {
  final _customTaskCtrl = TextEditingController();
  StartSuggestionModel? _suggestion;
  bool _loading = false;
  String? _error;
  int _selectedMinutes = 5;

  @override
  void initState() {
    super.initState();
    if (widget.preloadedSuggestion != null && !widget.initialShrink) {
      _suggestion = widget.preloadedSuggestion;
      _selectedMinutes =
          widget.initialSelectedMinutes ?? _suggestion!.suggestedMinutes;
    } else {
      _fetchSuggestion(
        taskTitle: widget.initialTaskTitle,
        sourceType: widget.sourceType,
        sourceId: widget.sourceId,
        shrink: widget.initialShrink,
      );
    }
  }

  @override
  void dispose() {
    _customTaskCtrl.dispose();
    super.dispose();
  }

  Future<void> _fetchSuggestion({
    String? taskTitle,
    String sourceType = 'chat',
    String? sourceId,
    bool shrink = false,
    bool changeTask = false,
  }) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await widget.apiClient.helpStart(
        userId: widget.userId,
        taskTitle: taskTitle,
        sourceType: sourceType,
        sourceId: sourceId,
        currentStep: _suggestion?.stepText,
        shrink: shrink,
        changeTask: changeTask,
      );
      if (mounted) {
        setState(() {
          _suggestion = res;
          _selectedMinutes = res.suggestedMinutes;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = friendlyUiError(
            e,
            fallback: 'تعذر تحضير خطوة البداية حاليًا، جرّب مرة أخرى.',
          );
        });
      }
    }
  }

  Future<void> _launchFocus() async {
    final s = _suggestion;
    if (s == null || s.needsTask) return;
    final hostContext = Navigator.of(context).context;
    if (widget.focusController.hasActiveOrPaused) {
      if (!mounted) return;
      Navigator.pop(context);
      if (!hostContext.mounted) return;
      await showFocusSessionSheet(
        context: hostContext,
        focusController: widget.focusController,
        apiClient: widget.apiClient,
        userId: widget.userId,
        notificationsEnabled: widget.notificationsEnabled,
        onEnableNotificationsRequested: widget.onEnableNotificationsRequested,
      );
      return;
    }
    try {
      await widget.focusController.startSession(
        taskTitle: s.taskTitle,
        durationMinutes: _selectedMinutes,
        sourceType: s.sourceType,
        sourceId: s.sourceId,
        stepText: s.stepText,
      );
      if (!mounted) return;
      Navigator.pop(context);
      if (!hostContext.mounted) return;
      await showFocusSessionSheet(
        context: hostContext,
        focusController: widget.focusController,
        apiClient: widget.apiClient,
        userId: widget.userId,
        notificationsEnabled: widget.notificationsEnabled,
        onEnableNotificationsRequested: widget.onEnableNotificationsRequested,
      );
    } catch (e) {
      if (mounted) {
        setState(() => _error = friendlyUiError(
              e,
              fallback: 'تعذر بدء جلسة التركيز حاليًا، جرّب مرة أخرى.',
            ));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(18, 16, 18, 18 + bottomInset),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.bolt_rounded, color: AppTheme.teal, size: 22),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'ساعدني أبدأ',
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                    ),
                  ),
                  IconButton(
                    tooltip: 'إغلاق',
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (_loading)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 28),
                  child: Column(
                    children: [
                      CircularProgressIndicator(color: AppTheme.of(context).teal),
                      const SizedBox(height: 10),
                      Text(
                        'بنجهّز أصغر خطوة واضحة للمهمة...',
                        style: TextStyle(
                          color: AppTheme.of(context).textMuted,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                )
              else if (_error != null)
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppTheme.danger.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_error!, style: const TextStyle(fontSize: 13)),
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: () => _fetchSuggestion(
                          taskTitle: widget.initialTaskTitle,
                          sourceType: widget.sourceType,
                          sourceId: widget.sourceId,
                        ),
                        child: const Text('حاول مرة أخرى'),
                      ),
                    ],
                  ),
                )
              else if (_suggestion != null && _suggestion!.needsTask) ...[
                Text(
                  _suggestion!.question ??
                      'إيه المهمة الواحدة اللي تحب تبدأ فيها دلوقتي؟',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 10),
                if (_suggestion!.candidates.isNotEmpty) ...[
                  Text(
                    'أو اختار من مهامك الحالية:',
                    style: TextStyle(
                      color: AppTheme.of(context).textMuted,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: _suggestion!.candidates
                        .map(
                          (c) => ActionChip(
                            label: Text(
                              c.taskTitle,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onPressed: () => _fetchSuggestion(
                              taskTitle: c.taskTitle,
                              sourceType: c.sourceType,
                              sourceId: c.sourceId,
                            ),
                          ),
                        )
                        .toList(),
                  ),
                  const SizedBox(height: 12),
                ],
                TextField(
                  controller: _customTaskCtrl,
                  decoration: const InputDecoration(
                    labelText: 'اكتب المهمة (مثال: مذاكرة أول درس فيزياء)',
                    isDense: true,
                  ),
                  onSubmitted: (v) {
                    if (v.trim().isNotEmpty) {
                      _fetchSuggestion(taskTitle: v.trim());
                    }
                  },
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: () {
                    final v = _customTaskCtrl.text.trim();
                    if (v.isEmpty) return;
                    _fetchSuggestion(taskTitle: v);
                  },
                  icon: const Icon(Icons.auto_awesome_rounded, size: 18),
                  label: const Text('اقترح خطوة بداية'),
                ),
              ] else if (_suggestion != null) ...[
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppTheme.of(context).cardElevated,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: AppTheme.of(context).teal.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'المهمة: ${_suggestion!.taskTitle}',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: AppTheme.of(context).teal,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _suggestion!.stepText,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          height: 1.5,
                          color: AppTheme.of(context).textPrimary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'ملاحظة: ده اقتراح خطوة بداية بس — مش بيتسجل كإنجاز أو تذكير غير بموافقتك.',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: AppTheme.of(context).textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'اختار مدة الجلسة (مقترح 5 د، وتقدر تغيّرها لـ 10 أو 25):',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.of(context).textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    if (_suggestion!.suggestedMinutes < 5 || _selectedMinutes < 5)
                      ChoiceChip(
                        label: Text(
                          '${_suggestion!.suggestedMinutes < 5 ? _suggestion!.suggestedMinutes : _selectedMinutes} د (أصغر)',
                        ),
                        selected: _selectedMinutes < 5,
                        onSelected: (_) => setState(
                          () => _selectedMinutes = _suggestion!.suggestedMinutes < 5
                              ? _suggestion!.suggestedMinutes
                              : 2,
                        ),
                      ),
                    for (final m in ({
                      5,
                      10,
                      25,
                      if (_suggestion!.suggestedMinutes >= 5)
                        _suggestion!.suggestedMinutes,
                      if (_selectedMinutes >= 5) _selectedMinutes,
                    }.toList()..sort()))
                      ChoiceChip(
                        label: Text(
                          m == _suggestion!.suggestedMinutes
                              ? '$m د (مقترحة)'
                              : '$m د',
                        ),
                        selected: _selectedMinutes == m,
                        onSelected: (_) => setState(() => _selectedMinutes = m),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: widget.focusController.busy ? null : _launchFocus,
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: Text(
                    widget.focusController.hasActiveOrPaused
                        ? 'فتح الجلسة النشطة الحالية'
                        : 'ابدأ جلسة تركيز ($_selectedMinutes د)',
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _fetchSuggestion(
                          taskTitle: _suggestion!.taskTitle,
                          sourceType: _suggestion!.sourceType,
                          sourceId: _suggestion!.sourceId,
                          shrink: true,
                        ),
                        icon: const Icon(Icons.compress_rounded, size: 17),
                        label: const Text('صغّر الخطوة'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _fetchSuggestion(changeTask: true),
                        icon: const Icon(Icons.swap_horiz_rounded, size: 17),
                        label: const Text('غيّر المهمة'),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _FocusSessionSheetBody extends StatefulWidget {
  final FocusSessionController focusController;
  final VirtualMumApiClient? apiClient;
  final String? userId;
  final String? initialTaskTitle;
  final String sourceType;
  final String? sourceId;
  final String? stepText;
  final List<TaskStepModel> taskSteps;
  final int initialMinutes;
  final bool notificationsEnabled;
  final Future<bool> Function()? onEnableNotificationsRequested;

  const _FocusSessionSheetBody({
    required this.focusController,
    this.apiClient,
    this.userId,
    this.initialTaskTitle,
    required this.sourceType,
    this.sourceId,
    this.stepText,
    this.taskSteps = const [],
    required this.initialMinutes,
    required this.notificationsEnabled,
    this.onEnableNotificationsRequested,
  });

  @override
  State<_FocusSessionSheetBody> createState() => _FocusSessionSheetBodyState();
}

class _FocusSessionSheetBodyState extends State<_FocusSessionSheetBody> {
  final _customMinCtrl = TextEditingController(text: '15');
  late int _pickedMinutes;
  String? _chosenStepText;
  bool _starting = false;
  bool _notifReady = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _pickedMinutes = widget.initialMinutes;
    _notifReady = widget.notificationsEnabled;
    if (widget.stepText != null && widget.stepText!.trim().isNotEmpty) {
      _chosenStepText = widget.stepText!.trim();
    }
  }

  @override
  void dispose() {
    _customMinCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickCustomMinutes() async {
    final res = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('مدة مخصصة (بالدقائق)'),
        content: TextField(
          controller: _customMinCtrl,
          keyboardType: TextInputType.number,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'مثال: 15 أو 45'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () {
              final v = int.tryParse(_customMinCtrl.text.trim());
              if (v != null && v >= 1 && v <= 180) {
                Navigator.pop(ctx, v);
              }
            },
            child: const Text('تأكيد'),
          ),
        ],
      ),
    );
    if (res != null && mounted) {
      setState(() => _pickedMinutes = res);
    }
  }

  Future<void> _startNew() async {
    final title = (widget.initialTaskTitle ?? '').trim();
    if (title.isEmpty) return;
    if (widget.taskSteps.isNotEmpty && _chosenStepText == null) {
      setState(() => _error = 'اختار الخطوة اللي تحب تشتغل عليها أولاً.');
      return;
    }
    setState(() {
      _starting = true;
      _error = null;
    });
    try {
      await widget.focusController.startSession(
        taskTitle: title,
        durationMinutes: _pickedMinutes,
        sourceType: widget.sourceType,
        sourceId: widget.sourceId,
        stepText: (_chosenStepText != null && _chosenStepText!.isNotEmpty)
            ? _chosenStepText
            : widget.stepText,
      );
    } catch (e) {
      if (mounted) {
        setState(() => _error = friendlyUiError(
              e,
              fallback: 'تعذر بدء جلسة التركيز حاليًا، جرّب مرة أخرى.',
            ));
      }
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  Future<void> _runControllerAction(Future<void> Function() fn) async {
    try {
      await fn();
    } catch (e) {
      if (mounted) {
        setState(() => _error = friendlyUiError(e));
      }
    }
  }

  Future<void> _handleDoneOutcome(FocusSessionModel sess) async {
    FocusSessionModel? finished;
    try {
      finished = await widget.focusController.finish('done');
    } catch (e) {
      if (mounted) setState(() => _error = friendlyUiError(e));
      return;
    }
    if (!mounted || finished == null) return;

    // Timer completion NEVER auto-completes the task without explicit user confirmation.
    if (sess.sourceId != null &&
        (sess.sourceType == 'reminder' || sess.sourceType == 'daily_plan') &&
        widget.focusController.onConfirmLinkedTaskDone != null) {
      final confirmTask = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('تسجيل إنجاز المهمة'),
          content: Text(
            'عاش! سجّلنا نتيجة جلسة التركيز.\nتحب كمان نعلّم "${sess.taskTitle}" كمكتملة؟',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('لا، خليها مفتوحة'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('أيوه، تمت ✅'),
            ),
          ],
        ),
      );
      if (confirmTask == true) {
        await widget.focusController.onConfirmLinkedTaskDone!(
          sess.sourceType,
          sess.sourceId,
        );
      }
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم تسجيل نتيجة الجلسة بنجاح ✅')),
      );
    }
    if (mounted) Navigator.pop(context);
  }

  Future<void> _handleNeedMoreTime(FocusSessionModel sess) async {
    final hostContext = Navigator.of(context).context;
    try {
      await widget.focusController.finish('need_more_time');
    } catch (e) {
      if (mounted) setState(() => _error = friendlyUiError(e));
      return;
    }
    if (!mounted) return;
    Navigator.pop(context);
    if (!hostContext.mounted) return;
    await showFocusSessionSheet(
      context: hostContext,
      focusController: widget.focusController,
      apiClient: widget.apiClient,
      userId: widget.userId,
      initialTaskTitle: sess.taskTitle,
      sourceType: sess.sourceType,
      sourceId: sess.sourceId,
      stepText: sess.stepText,
      initialMinutes: 10,
      notificationsEnabled: _notifReady,
      onEnableNotificationsRequested: widget.onEnableNotificationsRequested,
    );
  }

  Future<void> _handleCouldNotStart(FocusSessionModel sess) async {
    final hostContext = Navigator.of(context).context;
    try {
      await widget.focusController.finish('could_not_start');
    } catch (e) {
      if (mounted) setState(() => _error = friendlyUiError(e));
      return;
    }
    if (!mounted) return;
    Navigator.pop(context);
    if (!hostContext.mounted) return;
    if (widget.apiClient != null && widget.userId != null) {
      await showHelpMeStartSheet(
        context: hostContext,
        apiClient: widget.apiClient!,
        userId: widget.userId!,
        focusController: widget.focusController,
        initialTaskTitle: sess.taskTitle,
        sourceType: sess.sourceType,
        sourceId: sess.sourceId,
        initialShrink: true,
        notificationsEnabled: _notifReady,
        onEnableNotificationsRequested: widget.onEnableNotificationsRequested,
      );
    }
  }

  Future<void> _requestNotifOptional() async {
    final cb = widget.onEnableNotificationsRequested;
    if (cb == null) return;
    final ok = await cb();
    if (mounted && ok) {
      setState(() => _notifReady = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.focusController,
      builder: (context, _) {
        final sess = widget.focusController.activeSession;
        final secs = widget.focusController.displaySeconds;

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 20),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.timer_rounded, color: AppTheme.teal),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'جلسة تركيز',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'تصغير',
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _error!,
                      style: const TextStyle(color: AppTheme.danger, fontSize: 12.5),
                    ),
                  ],
                  if (sess == null) ...[
                    Text(
                      'المهمة: ${widget.initialTaskTitle ?? "تركيز حر"}',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (widget.taskSteps.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(
                        'اختر الخطوة النشطة لهذه الجلسة:',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.of(context).textMuted,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (int i = 0; i < widget.taskSteps.length; i++)
                            ChoiceChip(
                              label: Text(
                                '${i + 1}. ${widget.taskSteps[i].title}',
                                style: TextStyle(
                                  fontSize: 12,
                                  decoration: widget.taskSteps[i].isDone
                                      ? TextDecoration.lineThrough
                                      : null,
                                ),
                              ),
                              selected: _chosenStepText ==
                                  widget.taskSteps[i].title,
                              onSelected: (_) => setState(() {
                                _error = null;
                                _chosenStepText = widget.taskSteps[i].title;
                              }),
                            ),
                          ChoiceChip(
                            label: const Text(
                              'المهمة كلها بدون خطوة محددة',
                              style: TextStyle(fontSize: 12),
                            ),
                            selected: _chosenStepText == '',
                            onSelected: (_) => setState(() {
                              _error = null;
                              _chosenStepText = '';
                            }),
                          ),
                        ],
                      ),
                    ] else if (widget.stepText != null &&
                        widget.stepText!.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        widget.stepText!,
                        style: TextStyle(
                          color: AppTheme.of(context).textMuted,
                          fontSize: 13,
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    Text(
                      'اختار مدة الجلسة:',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: AppTheme.of(context).textMuted,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final m in const [5, 10, 25])
                          ChoiceChip(
                            label: Text('$m دقايق'),
                            selected: _pickedMinutes == m,
                            onSelected: (_) => setState(() => _pickedMinutes = m),
                          ),
                        ActionChip(
                          avatar: const Icon(Icons.edit_rounded, size: 15),
                          label: Text(
                            [5, 10, 25].contains(_pickedMinutes)
                                ? 'مدة مخصصة'
                                : '$_pickedMinutes دقيقة',
                          ),
                          onPressed: _pickCustomMinutes,
                        ),
                      ],
                    ),
                    if (!_notifReady && widget.onEnableNotificationsRequested != null) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppTheme.of(context).cardElevated,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.notifications_none_rounded,
                                color: AppTheme.of(context).amberGlow, size: 18),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                kIsWeb
                                    ? 'اختياري: تفعيل الإشعارات بيساعد في التنبيه، لكن تنبيه انتهاء الجلسة في المتصفح قد يتوقف لو قفلت الصفحة؛ بنحفظ وقتك الفعلي ونكمل لما ترجع.'
                                    : 'اختياري: فعّل الإشعارات عشان ننبّهك أول ما الجلسة تخلص.',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: AppTheme.of(context).textMuted,
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: _requestNotifOptional,
                              child: const Text('تفعيل'),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: _starting ? null : _startNew,
                      icon: const Icon(Icons.play_arrow_rounded),
                      label: Text(_starting ? 'جاري البدء...' : 'ابدأ الجلسة الآن ($_pickedMinutes د)'),
                    ),
                  ] else ...[
                    if (widget.initialTaskTitle != null &&
                        widget.initialTaskTitle!.trim().isNotEmpty &&
                        widget.initialTaskTitle!.trim() != sess.taskTitle.trim()) ...[
                      Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppTheme.of(context).amberGlow.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: AppTheme.of(context).amberGlow.withValues(alpha: 0.4),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              'توجد جلسة مفتوحة الآن لمهمة «${sess.taskTitle}» — لا يمكن فتح جلستين في نفس الوقت.',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.of(context).textPrimary,
                              ),
                            ),
                            const SizedBox(height: 6),
                            OutlinedButton(
                              onPressed: widget.focusController.busy
                                  ? null
                                  : () => _runControllerAction(() async {
                                        await widget.focusController
                                            .finish('ended_early');
                                        await _startNew();
                                      }),
                              child: Text('أنهِ السابقة وابدأ «${widget.initialTaskTitle}»'),
                            ),
                          ],
                        ),
                      ),
                    ],
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: AppTheme.of(context).cardElevated,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: (secs <= 0 && sess.status == 'active'
                                  ? AppTheme.of(context).amberGlow
                                  : AppTheme.of(context).teal)
                              .withValues(alpha: 0.45),
                        ),
                      ),
                      child: Column(
                        children: [
                          Text(
                            sess.taskTitle,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: AppTheme.of(context).textPrimary,
                            ),
                          ),
                          if (sess.stepText != null && sess.stepText!.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text(
                              sess.stepText!,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 13,
                                color: AppTheme.of(context).textMuted,
                              ),
                            ),
                          ],
                          const SizedBox(height: 14),
                          ValueListenableBuilder<int>(
                            valueListenable:
                                widget.focusController.remainingSecondsNotifier,
                            builder: (context, liveSecs, _) {
                              final mm = (liveSecs ~/ 60).toString().padLeft(2, '0');
                              final ss = (liveSecs % 60).toString().padLeft(2, '0');
                              final finished = liveSecs <= 0 && sess.status == 'active';
                              return Text(
                                '$mm:$ss',
                                style: TextStyle(
                                  fontSize: 44,
                                  fontWeight: FontWeight.w900,
                                  color: finished
                                      ? AppTheme.amberGlow
                                      : AppTheme.teal,
                                ),
                              );
                            },
                          ),
                          const SizedBox(height: 6),
                          Text(
                            secs <= 0 && sess.status == 'active'
                                ? (sess.expiredWhileAway
                                    ? 'انتهى وقت الجلسة أثناء غيابك — عملت إيه؟'
                                    : 'انتهى وقت الجلسة! عملت إيه؟')
                                : (sess.status == 'paused'
                                    ? 'الجلسة متوقفة مؤقتًا (وقتك محفوظ بالضبط)'
                                    : 'الجلسة شغالة — ركّز في خطوتك الصغيرة فقط'),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: AppTheme.of(context).textMuted,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    if (secs > 0 || sess.status == 'paused') ...[
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: widget.focusController.busy
                                  ? null
                                  : () => _runControllerAction(() => sess.status == 'paused'
                                      ? widget.focusController.resume()
                                      : widget.focusController.pause()),
                              icon: Icon(
                                sess.status == 'paused'
                                    ? Icons.play_arrow_rounded
                                    : Icons.pause_rounded,
                              ),
                              label: Text(
                                sess.status == 'paused' ? 'استكمال' : 'إيقاف مؤقت',
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppTheme.of(context).coral,
                              ),
                              onPressed: widget.focusController.busy
                                  ? null
                                  : () {
                                      final nav = Navigator.of(context);
                                      _runControllerAction(() async {
                                        await widget.focusController
                                            .finish('ended_early');
                                        if (mounted) nav.pop();
                                      });
                                    },
                              icon: const Icon(Icons.stop_rounded),
                              label: const Text('إنهاء'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      const Divider(),
                      const SizedBox(height: 8),
                      Text(
                        'أو سجل النتيجة مباشرة:',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppTheme.of(context).textMuted,
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    FilledButton.icon(
                      onPressed: widget.focusController.busy
                          ? null
                          : () => _handleDoneOutcome(sess),
                      icon: const Icon(Icons.check_circle_outline_rounded),
                      label: const Text('خلصت ✅'),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: widget.focusController.busy
                          ? null
                          : () => _handleNeedMoreTime(sess),
                      icon: const Icon(Icons.more_time_rounded),
                      label: const Text('محتاج وقت كمان'),
                    ),
                    const SizedBox(height: 8),
                    TextButton.icon(
                      onPressed: widget.focusController.busy
                          ? null
                          : () => _handleCouldNotStart(sess),
                      icon: const Icon(Icons.compress_rounded),
                      label: const Text('ما قدرتش أبدأ — صغّر الخطوة'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
