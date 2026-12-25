import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api/api_client.dart';
import '../../core/models/models.dart';
import '../../core/services/notification_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/arabic_date.dart';
import '../../core/utils/image_helper.dart';
import '../../core/utils/push_helper.dart';
import '../../core/utils/voice_helper.dart';
import '../../core/widgets/cosmic_backdrop.dart';
import '../../core/widgets/focus_start_sheet.dart';
import '../../core/widgets/preferences_sheet.dart';
import '../../core/widgets/task_breakdown_sheet.dart';

const List<String> _kWaitingTipsAndFacts = [
  '🔍 بنراجع سياق المحادثة والمعلومات المرتبطة بطلبك...',
  '⏱️ بنجهّز التذكير أو الخطوة العملية المناسبة...',
  '✅ بنتأكد من دقة التوقيت ومطابقة الرد قبل العرض...',
];

class _QueuedChatItem {
  final String text;
  final String? imageB64;
  final String? imageMime;
  final Uint8List? imageBytes;
  final RecordedAudio? voiceAudio;
  final String clientRequestId;
  final String? threadId;

  const _QueuedChatItem({
    required this.text,
    this.imageB64,
    this.imageMime,
    this.imageBytes,
    this.voiceAudio,
    required this.clientRequestId,
    this.threadId,
  });
}

class ChatScreen extends StatefulWidget {
  final VirtualMumApiClient apiClient;
  final UserProfile user;
  final void Function(UserProfile updated)? onUserUpdated;
  final VoidCallback onRemindersOrMemoriesUpdated;
  final bool notificationsEnabled;
  final Future<bool> Function()? onEnableNotificationsRequested;
  final ValueNotifier<int>? clearSignal;
  final FocusSessionController? focusController;
  final String Function(
    String text, {
    String? preferredLang,
    String voiceGender,
    void Function()? onEnded,
  })? speakTextOverride;

  const ChatScreen({
    super.key,
    required this.apiClient,
    required this.user,
    this.onUserUpdated,
    required this.onRemindersOrMemoriesUpdated,
    this.notificationsEnabled = false,
    this.onEnableNotificationsRequested,
    this.clearSignal,
    this.focusController,
    this.speakTextOverride,
  });

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _controller = TextEditingController();
  final _composerFocusNode = FocusNode();
  final _scrollController = ScrollController();
  final _picker = ImagePicker();
  final List<ChatMessageModel> _messages = [];
  bool _loadingHistory = true;
  bool _sending = false;
  bool _takingLong = false;
  int _tipIndex = 0;
  Timer? _longWaitTimer;
  Timer? _tipCycleTimer;
  bool _incognito = false;
  bool _switchingRole = false;
  String? _pendingImageBase64;
  String? _pendingImageMimeType;
  String? _pendingImageName;
  Uint8List? _pendingImageBytes;
  bool _recording = false;
  int _recordingSeconds = 0;
  Timer? _recordingTimer;
  String? _speakingMsgId;
  String? _loadingVoiceMsgId;
  late String _voiceGender;
  final Map<String, Map<String, String>> _ttsAudioCache = {};
  final Set<String> _expandedMsgIds = {};
  final Map<String, DailyPlanItemModel> _approvedBreakdownByMsgId = {};
  final Map<String, ReminderModel> _editedRemindersById = {};
  final Set<String> _cancelledReminderIds = {};
  final Map<String, List<DailyPlanItemModel>> _editablePlanDrafts = {};
  final Set<String> _savedPlanDraftMsgIds = {};
  final Set<String> _savedRecurrenceMsgIds = {};
  final Set<String> _savedPrefMsgIds = {};
  final Set<String> _dismissedCardMsgIds = {};
  final Set<String> _startingFocusMsgIds = {};
  final Set<String> _failedFocusMsgIds = {};
  final Map<String, int> _suggestionMinutesByMsgId = {};
  bool _showQuickChips = true;
  bool _micExplainedOnce = false;
  bool _pushGrantedLocal = false;
  bool _firstChatTracked = false;
  CrisisSupportCard? _activeCrisisCard;
  final List<_QueuedChatItem> _sendQueue = [];
  int _reqSeq = 0;
  int _historyLoadGen = 0;
  String? _activeStreamMsgId;
  ApiCancelToken? _activeStreamCancel;
  final ValueNotifier<String> _streamingText = ValueNotifier<String>('');
  int _lastStreamUiMs = 0;
  int _lastScrollMs = 0;
  FocusSessionController? _ownedFocusController;
  final List<ChatThreadModel> _threads = [];
  String? _activeThreadId;
  bool _sidebarOpen = true;
  bool _creatingThread = false;
  final Set<String> _prefetchingTtsKeys = <String>{};

  ChatThreadModel? get _activeThread {
    final tid = _activeThreadId;
    if (tid == null) return null;
    for (final t in _threads) {
      if (t.id == tid) return t;
    }
    return null;
  }

  bool get _canSpeakAudio => kIsWeb || widget.speakTextOverride != null;

  String _speakTextAdapter(
    String text, {
    String? preferredLang,
    String voiceGender = 'female',
    void Function()? onEnded,
  }) {
    final override = widget.speakTextOverride;
    if (override != null) {
      return override(
        text,
        preferredLang: preferredLang,
        voiceGender: voiceGender,
        onEnded: onEnded,
      );
    }
    return speakText(
      text,
      preferredLang: preferredLang,
      voiceGender: voiceGender,
      onEnded: onEnded,
    );
  }

  Future<void> _prefetchTts(
    ChatMessageModel msg, {
    required String gender,
  }) async {
    if (!kIsWeb) return;
    final clean = msg.content.trim();
    if (clean.isEmpty || clean.length > 1400) return;
    final cacheKey = '${msg.id}::$gender';
    if (_ttsAudioCache.containsKey(cacheKey) ||
        _prefetchingTtsKeys.contains(cacheKey)) {
      return;
    }
    _prefetchingTtsKeys.add(cacheKey);
    try {
      final res = await widget.apiClient.synthesizeSpeech(
        userId: widget.user.id,
        text: clean,
        voiceGender: gender,
        baselineRole: widget.user.baselineRole,
        locale: widget.user.locale,
      );
      final b64 = (res['audio_base64'] as String?) ?? '';
      final mime = (res['mime_type'] as String?) ?? 'audio/wav';
      if (b64.isNotEmpty) {
        _ttsAudioCache[cacheKey] = {'base64': b64, 'mime': mime};
      }
    } catch (_) {
      // Instant Web Speech handles playback; neural prefetch is best-effort.
    } finally {
      _prefetchingTtsKeys.remove(cacheKey);
    }
  }

  FocusSessionController get _effectiveFocusController =>
      widget.focusController ??
      (_ownedFocusController ??= FocusSessionController(
        apiClient: widget.apiClient,
        userId: widget.user.id,
      ));

  bool get _isRoasting => widget.user.baselineRole == 'roasting_mum';

  bool get _hasNotificationChannel {
    final emailAddr =
        (widget.user.notificationEmail ?? widget.user.email ?? '').trim();
    return _pushGrantedLocal ||
        widget.notificationsEnabled ||
        (widget.user.emailNotifications && emailAddr.isNotEmpty);
  }

  @override
  void initState() {
    super.initState();
    _incognito = widget.user.incognitoDefault;
    _voiceGender = widget.user.voiceGender;
    _pushGrantedLocal = widget.notificationsEnabled;
    widget.clearSignal?.addListener(_onExternalClear);
    _loadHistory();
    _refreshPushPermissionState();
  }

  Future<void> _refreshPushPermissionState() async {
    if (!kIsWeb) return;
    try {
      final st = await getBrowserPushStatus();
      if (mounted) {
        final ready = st['subscribed'] == true;
        if (ready != _pushGrantedLocal) {
          setState(() => _pushGrantedLocal = ready);
        }
      }
    } catch (_) {}
  }

  void _onExternalClear() {
    if (!mounted) return;
    setState(() {
      _messages.clear();
      _threads.clear();
      _activeThreadId = null;
      _activeCrisisCard = null;
    });
  }

  @override
  void didUpdateWidget(ChatScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.clearSignal != widget.clearSignal) {
      oldWidget.clearSignal?.removeListener(_onExternalClear);
      widget.clearSignal?.addListener(_onExternalClear);
    }
    if (oldWidget.user.voiceGender != widget.user.voiceGender) {
      _voiceGender = widget.user.voiceGender;
    }
    if (oldWidget.notificationsEnabled != widget.notificationsEnabled &&
        widget.notificationsEnabled) {
      _pushGrantedLocal = true;
    }
  }

  @override
  void dispose() {
    widget.clearSignal?.removeListener(_onExternalClear);
    _activeStreamCancel?.cancel();
    _streamingText.dispose();
    _stopWaitingTimers();
    _recordingTimer?.cancel();
    cancelVoiceRecording();
    stopSpeaking();
    _ownedFocusController?.dispose();
    _controller.dispose();
    _composerFocusNode.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _cancelActiveTurn() {
    _activeStreamCancel?.cancel();
    _stopWaitingTimers();
    if (!mounted) return;
    setState(() {
      _sending = false;
      _takingLong = false;
      _sendQueue.clear();
    });
  }

  void _startWaitingTimers() {
    _stopWaitingTimers();
    _takingLong = false;
    _tipIndex = DateTime.now().second % _kWaitingTipsAndFacts.length;
    _longWaitTimer = Timer(const Duration(seconds: 4), () {
      if (!mounted || !_sending) return;
      setState(() => _takingLong = true);
      _scrollToBottom();
      _tipCycleTimer = Timer.periodic(const Duration(seconds: 4), (_) {
        if (!mounted || !_sending) return;
        setState(() {
          _tipIndex = (_tipIndex + 1) % _kWaitingTipsAndFacts.length;
        });
      });
    });
  }

  void _stopWaitingTimers() {
    _longWaitTimer?.cancel();
    _longWaitTimer = null;
    _tipCycleTimer?.cancel();
    _tipCycleTimer = null;
  }

  Future<void> _loadHistory({String? selectThreadId}) async {
    final gen = ++_historyLoadGen;
    try {
      List<ChatThreadModel> threads = const [];
      try {
        threads = await widget.apiClient.listChatThreads(widget.user.id);
      } catch (_) {
        threads = const [];
      }
      if (!mounted || gen != _historyLoadGen) return;

      String? targetThreadId = selectThreadId ?? _activeThreadId;
      if (threads.isNotEmpty) {
        final exists = targetThreadId != null &&
            threads.any((t) => t.id == targetThreadId);
        if (!exists) {
          targetThreadId = threads.first.id;
        }
      } else {
        targetThreadId = null;
      }

      final msgs = await widget.apiClient.getMessages(
        widget.user.id,
        threadId: targetThreadId,
      );
      if (mounted && gen == _historyLoadGen) {
        setState(() {
          _threads
            ..clear()
            ..addAll(threads);
          _activeThreadId = targetThreadId;
          _messages
            ..clear()
            ..addAll(msgs);
          _loadingHistory = false;
        });
      }
    } catch (_) {
      if (mounted && gen == _historyLoadGen) {
        setState(() => _loadingHistory = false);
      }
    }
  }

  Future<void> _selectThread(String threadId) async {
    if (threadId == _activeThreadId && !_loadingHistory) return;
    stopSpeaking();
    final gen = ++_historyLoadGen;
    setState(() {
      _activeThreadId = threadId;
      _loadingHistory = true;
      _messages.clear();
      _activeCrisisCard = null;
      _streamingText.value = '';
      _speakingMsgId = null;
      _loadingVoiceMsgId = null;
    });
    try {
      final msgs = await widget.apiClient.getMessages(
        widget.user.id,
        threadId: threadId,
      );
      if (mounted && gen == _historyLoadGen && _activeThreadId == threadId) {
        setState(() {
          _messages
            ..clear()
            ..addAll(msgs);
          _loadingHistory = false;
        });
        _scrollToBottom();
      }
    } catch (e) {
      if (mounted && gen == _historyLoadGen) {
        setState(() => _loadingHistory = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyUiError(e, fallback: 'تعذر فتح المحادثة.'))),
        );
      }
    }
  }

  Future<void> _createNewChatThread() async {
    if (_creatingThread) return;
    if (_activeThreadId != null && _messages.isEmpty && !_sending) {
      _composerFocusNode.requestFocus();
      return;
    }
    setState(() => _creatingThread = true);
    try {
      final created = await widget.apiClient.createChatThread(widget.user.id);
      if (!mounted) return;
      stopSpeaking();
      setState(() {
        if (created.id.isNotEmpty) {
          _threads.removeWhere((t) => t.id == created.id);
          _threads.insert(0, created);
          _activeThreadId = created.id;
        }
        _messages.clear();
        _activeCrisisCard = null;
        _streamingText.value = '';
        _speakingMsgId = null;
        _loadingVoiceMsgId = null;
      });
      _composerFocusNode.requestFocus();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyUiError(e, fallback: 'تعذر بدء محادثة جديدة.'))),
        );
      }
    } finally {
      if (mounted) setState(() => _creatingThread = false);
    }
  }

  void _upsertThreadFromTurn(
    ChatTurnResult res, {
    required String? fallbackThreadId,
    required String userPrompt,
    required String replyText,
  }) {
    final tid = (res.threadId != null && res.threadId!.isNotEmpty)
        ? res.threadId!
        : (fallbackThreadId ?? '');
    if (tid.isEmpty) return;

    final nowIso = DateTime.now().toIso8601String();
    final previewRaw = userPrompt.trim().isNotEmpty
        ? userPrompt.trim()
        : replyText.trim();
    final preview = previewRaw.length > 72
        ? '${previewRaw.substring(0, 72)}...'
        : previewRaw;
    final existingIdx = _threads.indexWhere((t) => t.id == tid);
    if (existingIdx >= 0) {
      final existing = _threads[existingIdx];
      final updatedTitle =
          (res.threadTitle != null && res.threadTitle!.trim().isNotEmpty)
              ? res.threadTitle!.trim()
              : existing.title;
      final updated = existing.copyWith(
        title: updatedTitle,
        messageCount: existing.messageCount + 2,
        lastMessagePreview: preview,
        updatedAt: nowIso,
      );
      _threads.removeAt(existingIdx);
      _threads.insert(0, updated);
    } else {
      final title =
          (res.threadTitle != null && res.threadTitle!.trim().isNotEmpty)
              ? res.threadTitle!.trim()
              : 'محادثة جديدة';
      _threads.insert(
        0,
        ChatThreadModel(
          id: tid,
          userId: widget.user.id,
          title: title,
          messageCount: 2,
          lastMessagePreview: preview,
          createdAt: nowIso,
          updatedAt: nowIso,
        ),
      );
    }
    if (_activeThreadId == null || _activeThreadId == fallbackThreadId) {
      _activeThreadId = tid;
    }
  }

  Future<void> _renameThreadDialog(ChatThreadModel thread) async {
    final nextTitle = await showDialog<String>(
      context: context,
      builder: (_) => _RenameThreadDialog(initialTitle: thread.title),
    );
    if (nextTitle == null || nextTitle.isEmpty || nextTitle == thread.title || !mounted) {
      return;
    }
    try {
      final updated = await widget.apiClient.renameChatThread(
        threadId: thread.id,
        userId: widget.user.id,
        title: nextTitle,
      );
      if (!mounted) return;
      setState(() {
        final idx = _threads.indexWhere((t) => t.id == thread.id);
        if (idx >= 0) {
          _threads[idx] = updated.id.isNotEmpty
              ? updated
              : _threads[idx].copyWith(title: nextTitle);
        }
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyUiError(e, fallback: 'تعذر تغيير الاسم.'))),
        );
      }
    }
  }

  Future<void> _deleteThreadConfirmed(ChatThreadModel thread) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('حذف المحادثة'),
        content: Text(
          'هل تريد حذف محادثة «${thread.title}»؟\n\nلن تتأثر باقي محادثاتك أو معلوماتك المحفوظة.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppTheme.danger),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    try {
      await widget.apiClient.deleteChatThread(
        threadId: thread.id,
        userId: widget.user.id,
      );
      if (!mounted) return;
      final wasActive = _activeThreadId == thread.id;
      setState(() {
        _threads.removeWhere((t) => t.id == thread.id);
        if (wasActive) {
          _activeThreadId = _threads.isNotEmpty ? _threads.first.id : null;
          _messages.clear();
          _activeCrisisCard = null;
        }
      });
      if (wasActive && _activeThreadId != null) {
        await _selectThread(_activeThreadId!);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyUiError(e, fallback: 'تعذر حذف المحادثة.'))),
        );
      }
    }
  }

  Future<void> _openThreadsSheet() async {
    final p = AppTheme.of(context);
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: p.surfaceElevated,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: SizedBox(
          height: (MediaQuery.sizeOf(ctx).height * 0.68).clamp(320.0, 560.0),
          child: _ChatTopicsSidebarPanel(
            threads: _threads,
            activeThreadId: _activeThreadId,
            creatingThread: _creatingThread,
            onNewChat: () {
              Navigator.of(ctx).pop();
              _createNewChatThread();
            },
            onSelectThread: (tid) {
              Navigator.of(ctx).pop();
              _selectThread(tid);
            },
            onRenameThread: (t) {
              Navigator.of(ctx).pop();
              _renameThreadDialog(t);
            },
            onDeleteThread: (t) {
              Navigator.of(ctx).pop();
              _deleteThreadConfirmed(t);
            },
          ),
        ),
      ),
    );
  }

  Future<void> _setBaselineRole(String nextRole) async {
    if (_switchingRole || nextRole == widget.user.baselineRole) return;
    setState(() => _switchingRole = true);
    try {
      final updated = await widget.apiClient.updateBaselineRole(
        widget.user.id,
        nextRole,
      );
      widget.onUserUpdated?.call(updated);
      widget.onRemindersOrMemoriesUpdated();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              nextRole == 'roasting_mum'
                  ? 'تم تفعيل وضع العصبي / Roasting 🔥 جهّز نفسك للتهزيق اللطيف!'
                  : 'تم تحديث أسلوب المساعد بنجاح ✨',
            ),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyUiError(e, fallback: 'تعذر تغيير النمط.'))),
        );
      }
    } finally {
      if (mounted) setState(() => _switchingRole = false);
    }
  }

  Future<void> _setVoiceGender(String nextVoice) async {
    if (nextVoice == _voiceGender) return;
    stopSpeaking();
    setState(() {
      _voiceGender = nextVoice;
      _speakingMsgId = null;
      _loadingVoiceMsgId = null;
    });
    try {
      final updated = await widget.apiClient.updateConsents(
        widget.user.id,
        voiceGender: nextVoice,
      );
      widget.onUserUpdated?.call(updated);
    } catch (_) {
      // Keep local choice active even if offline briefly
    }
  }

  Future<void> _clearConversation() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('حذف المحادثة'),
        content: const Text(
          'هل تريد حذف سجل الرسائل في هذه المحادثة؟\n\nلن تتأثر تذكيراتك أو معلوماتك المحفوظة في تبويب «معلوماتي».',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.danger,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('حذف المحادثة'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    try {
      await widget.apiClient.clearMessages(
        widget.user.id,
        threadId: _activeThreadId,
      );
      if (mounted) {
        setState(() {
          _messages.clear();
          _activeCrisisCard = null;
          if (_activeThreadId != null) {
            final idx = _threads.indexWhere((t) => t.id == _activeThreadId);
            if (idx >= 0) {
              _threads[idx] = _threads[idx].copyWith(
                messageCount: 0,
                lastMessagePreview: '',
              );
            }
          }
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم حذف المحادثة بنجاح.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyUiError(e, fallback: 'تعذر حذف المحادثة.'))),
        );
      }
    }
  }

  Future<void> _openCustomizerSheet() async {
    final p = AppTheme.of(context);
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: p.surfaceElevated,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        String selectedRole = widget.user.baselineRole;
        String selectedVoice = _voiceGender;
        bool selectedIncognito = _incognito;

        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final sp = AppTheme.of(ctx);
            return Padding(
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
                        Icon(Icons.tune_rounded, color: sp.primary),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text(
                            'تخصيص المساعد',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'صوت الردود:',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        ChoiceChip(
                          label: const Text('صوت بنت 👩'),
                          selected: selectedVoice == 'female',
                          onSelected: (_) {
                            setSheetState(() => selectedVoice = 'female');
                            _setVoiceGender('female');
                          },
                        ),
                        ChoiceChip(
                          label: const Text('صوت ولد 👨'),
                          selected: selectedVoice == 'male',
                          onSelected: (_) {
                            setSheetState(() => selectedVoice = 'male');
                            _setVoiceGender('male');
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'نبرة المحادثة:',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ChoiceChip(
                          label: const Text('دافئة ورعاية ❤️'),
                          selected: selectedRole == 'warm_companion',
                          onSelected: _switchingRole
                              ? null
                              : (_) {
                                  setSheetState(
                                      () => selectedRole = 'warm_companion');
                                  _setBaselineRole('warm_companion');
                                },
                        ),
                        ChoiceChip(
                          label: const Text('صديق مرح 😄'),
                          selected: selectedRole == 'encouraging_friend',
                          onSelected: _switchingRole
                              ? null
                              : (_) {
                                  setSheetState(
                                      () => selectedRole = 'encouraging_friend');
                                  _setBaselineRole('encouraging_friend');
                                },
                        ),
                        ChoiceChip(
                          label: const Text('عملي هادئ ✨'),
                          selected: selectedRole == 'calm_organizer',
                          onSelected: _switchingRole
                              ? null
                              : (_) {
                                  setSheetState(
                                      () => selectedRole = 'calm_organizer');
                                  _setBaselineRole('calm_organizer');
                                },
                        ),
                        ChoiceChip(
                          label: const Text('العصبي 🔥'),
                          selected: selectedRole == 'roasting_mum',
                          selectedColor: sp.amberGlow.withValues(alpha: 0.22),
                          onSelected: _switchingRole
                              ? null
                              : (_) {
                                  setSheetState(
                                      () => selectedRole = 'roasting_mum');
                                  _setBaselineRole('roasting_mum');
                                },
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: selectedIncognito,
                      onChanged: (v) {
                        setSheetState(() => selectedIncognito = v);
                        setState(() => _incognito = v);
                      },
                      title: const Text(
                        'الوضع المتخفي (بدون حفظ)',
                        style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                      ),
                      subtitle: Text(
                        'عند تفعيله لن تُحفظ الرسائل الجديدة في سجل المحادثة أو «معلوماتي».',
                        style: TextStyle(fontSize: 11.5, color: sp.textMuted),
                      ),
                    ),
                    Divider(color: sp.borderSubtle, height: 18),
                    PreferencesControlSection(
                      apiClient: widget.apiClient,
                      user: widget.user,
                      compact: true,
                      onUserUpdated: (updated) {
                        widget.onUserUpdated?.call(updated);
                        if (mounted) {
                          setState(() => _voiceGender = updated.voiceGender);
                        }
                      },
                    ),
                    Divider(color: sp.borderSubtle, height: 22),
                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        _clearConversation();
                      },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: sp.danger,
                        side: BorderSide(
                          color: sp.danger.withValues(alpha: 0.45),
                        ),
                      ),
                      icon: const Icon(Icons.delete_outline_rounded, size: 18),
                      label: const Text('حذف المحادثة'),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _pickImage() async {
    try {
      final picked = await _picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 80,
        maxWidth: 1280,
      );
      if (picked == null) return;
      final rawBytes = await picked.readAsBytes();
      if (rawBytes.isEmpty) {
        throw Exception('الملف فارغ');
      }
      final prepared = await prepareImageForUpload(
        rawBytes,
        filename: picked.name,
      );
      // Vercel Serverless request body limit is 4.5 MB (base64 adds ~33% overhead)
      if (prepared.bytes.lengthInBytes > 2800000) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('حجم الصورة كبير جداً، من فضلك اختر صورة أصغر من 3 ميجا.'),
            ),
          );
        }
        return;
      }
      setState(() {
        _pendingImageBase64 = prepared.base64Data;
        _pendingImageMimeType = prepared.mimeType;
        _pendingImageName = picked.name;
        _pendingImageBytes = prepared.bytes;
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyUiError(e, fallback: 'تعذر اختيار الصورة.'))),
        );
      }
    }
  }

  Future<void> _toggleVoiceRecording() async {
    if (_recording) {
      await _finishAndSendVoice();
      return;
    }
    if (!_micExplainedOnce) {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('استخدام الميكروفون 🎙️'),
          content: const Text(
            'نحتاج إذن الميكروفون فقط لسماع رسالتك الصوتية وتحويلها لنص داخل المحادثة.\nيمكنك الرفض الآن والكتابة بشكل طبيعي دون تعطيل أي ميزة.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('ليس الآن'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('متابعة للتسجيل'),
            ),
          ],
        ),
      );
      if (proceed != true || !mounted) return;
      _micExplainedOnce = true;
    }
    final status = await startVoiceRecording();
    if (!mounted) return;
    if (status == 'OK') {
      _recordingTimer?.cancel();
      setState(() {
        _recording = true;
        _recordingSeconds = 0;
      });
      _recordingTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted && _recording) {
          setState(() => _recordingSeconds += 1);
        }
      });
    } else {
      final friendly = status.startsWith('INFO:')
          ? status.substring(5)
          : 'تعذر تشغيل الميكروفون: $status';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(friendly)),
      );
    }
  }

  void _cancelRecordingUi() {
    _recordingTimer?.cancel();
    _recordingTimer = null;
    cancelVoiceRecording();
    if (mounted) {
      setState(() {
        _recording = false;
        _recordingSeconds = 0;
      });
    }
  }

  Future<void> _finishAndSendVoice() async {
    _recordingTimer?.cancel();
    _recordingTimer = null;
    final recorded = await stopVoiceRecording();
    if (mounted) {
      setState(() {
        _recording = false;
        _recordingSeconds = 0;
      });
    }
    if (recorded == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('لم يتم التقاط صوت، جرّب التسجيل مرة أخرى.')),
        );
      }
      return;
    }
    await _send(null, recorded);
  }

  Future<void> _toggleSpeakMessage(ChatMessageModel msg) async {
    if (_speakingMsgId == msg.id || _loadingVoiceMsgId == msg.id) {
      stopSpeaking();
      setState(() {
        _speakingMsgId = null;
        _loadingVoiceMsgId = null;
      });
      return;
    }

    if (!_canSpeakAudio) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('الاستماع الصوتي متاح حالياً في نسخة الويب 🌐'),
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }

    stopSpeaking();
    final cacheKey = '${msg.id}::$_voiceGender';
    final cached = _ttsAudioCache[cacheKey];
    if (cached != null) {
      final playRes = playAudioBase64(
        cached['base64']!,
        cached['mime']!,
        onEnded: () {
          if (mounted && _speakingMsgId == msg.id) {
            setState(() => _speakingMsgId = null);
          }
        },
      );
      if (playRes == 'OK') {
        setState(() {
          _loadingVoiceMsgId = null;
          _speakingMsgId = msg.id;
        });
        return;
      }
    }

    // Play immediately with local pre-warmed speech engine so zero HTTP stall blocks the click.
    final lang = widget.user.locale.startsWith('ar') ? 'ar-EG' : 'en-US';
    final instantRes = _speakTextAdapter(
      msg.content,
      preferredLang: lang,
      voiceGender: _voiceGender,
      onEnded: () {
        if (mounted && _speakingMsgId == msg.id) {
          setState(() => _speakingMsgId = null);
        }
      },
    );
    if (instantRes == 'OK') {
      setState(() {
        _loadingVoiceMsgId = null;
        _speakingMsgId = msg.id;
      });
      unawaited(_prefetchTts(msg, gender: _voiceGender));
      return;
    }

    // Fall back to neural TTS synthesis only if instant browser speech is unavailable.
    setState(() {
      _loadingVoiceMsgId = msg.id;
      _speakingMsgId = null;
    });

    try {
      final res = await widget.apiClient.synthesizeSpeech(
        userId: widget.user.id,
        text: msg.content,
        voiceGender: _voiceGender,
        baselineRole: widget.user.baselineRole,
        locale: widget.user.locale,
      );
      final b64 = (res['audio_base64'] as String?) ?? '';
      final mime = (res['mime_type'] as String?) ?? 'audio/wav';
      if (!mounted || _loadingVoiceMsgId != msg.id) return;
      if (b64.isNotEmpty) {
        _ttsAudioCache[cacheKey] = {'base64': b64, 'mime': mime};
        final playRes = playAudioBase64(
          b64,
          mime,
          onEnded: () {
            if (mounted && _speakingMsgId == msg.id) {
              setState(() => _speakingMsgId = null);
            }
          },
        );
        if (playRes == 'OK') {
          setState(() {
            _loadingVoiceMsgId = null;
            _speakingMsgId = msg.id;
          });
          return;
        }
      }
    } catch (_) {
      // Fall through to report unavailable speech below.
    }

    if (!mounted || _loadingVoiceMsgId != msg.id) return;
    setState(() {
      _loadingVoiceMsgId = null;
      _speakingMsgId = null;
    });
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذر تشغيل النطق الصوتي في هذا المتصفح.')),
      );
    }
  }

  Future<void> _send([
    String? quickPrompt,
    RecordedAudio? voiceAudio,
    String? reuseClientRequestId,
  ]) async {
    final text = (quickPrompt ?? _controller.text).trim();
    if (text.isEmpty && _pendingImageBase64 == null && voiceAudio == null) return;

    final imageB64 = _pendingImageBase64;
    final imageMime = _pendingImageMimeType ?? 'image/jpeg';
    final imageBytes = _pendingImageBytes;
    if (quickPrompt == null && voiceAudio == null) _controller.clear();
    final clientReqId = reuseClientRequestId ??
        'c-${DateTime.now().microsecondsSinceEpoch}-${_reqSeq++}';

    if (_sending) {
      final queuedThreadId = _activeThreadId;
      setState(() {
        _pendingImageBase64 = null;
        _pendingImageMimeType = null;
        _pendingImageName = null;
        _pendingImageBytes = null;
        _sendQueue.add(
          _QueuedChatItem(
            text: text,
            imageB64: imageB64,
            imageMime: imageMime,
            imageBytes: imageBytes,
            voiceAudio: voiceAudio,
            clientRequestId: clientReqId,
            threadId: queuedThreadId,
          ),
        );
      });
      return;
    }

    await _dispatchTurn(
      _QueuedChatItem(
        text: text,
        imageB64: imageB64,
        imageMime: imageMime,
        imageBytes: imageBytes,
        voiceAudio: voiceAudio,
        clientRequestId: clientReqId,
        threadId: _activeThreadId,
      ),
    );
  }

  Future<void> _dispatchTurn(_QueuedChatItem item) async {
    final text = item.text;
    final imageB64 = item.imageB64;
    final imageMime = item.imageMime ?? 'image/jpeg';
    final imageBytes = item.imageBytes;
    final voiceAudio = item.voiceAudio;
    final targetThreadId = item.threadId ?? _activeThreadId;

    final userMsgId = 'local-${DateTime.now().millisecondsSinceEpoch}-${_reqSeq++}';
    setState(() {
      _sending = true;
      _pendingImageBase64 = null;
      _pendingImageMimeType = null;
      _pendingImageName = null;
      _pendingImageBytes = null;
      _messages.add(
        ChatMessageModel(
          id: userMsgId,
          role: 'user',
          content: text.isNotEmpty
              ? text
              : (voiceAudio != null ? '🎙️ رسالة صوتية' : '[صورة مرفقة]'),
          mediaType: imageB64 != null
              ? 'image'
              : (voiceAudio != null ? 'audio' : null),
          isIncognito: _incognito,
          createdAt: DateTime.now().toIso8601String(),
          localImageBytes: imageBytes,
          deliveryState: 'sending',
          clientRequestId: item.clientRequestId,
        ),
      );
    });
    _startWaitingTimers();
    _scrollToBottom();

    final cancelToken = ApiCancelToken();
    _activeStreamCancel = cancelToken;

    try {
      ChatTurnResult? res;
      final canStream = imageB64 == null && voiceAudio == null;
      String? streamMsgId;

      if (canStream) {
        final buf = StringBuffer();
        _streamingText.value = '';
        _lastStreamUiMs = 0;
        try {
          await for (final ev in widget.apiClient.streamChat(
            userId: widget.user.id,
            message: text,
            threadId: targetThreadId,
            isIncognito: _incognito,
            notificationsReady: _hasNotificationChannel,
            clientRequestId: item.clientRequestId,
            cancelToken: cancelToken,
          )) {
            if (!mounted || cancelToken.isCancelled) break;
            final stillViewingTarget =
                _activeThreadId == null ||
                targetThreadId == null ||
                _activeThreadId == targetThreadId;
            if (ev.type == 'delta' && (ev.textChunk ?? '').isNotEmpty) {
              buf.write(ev.textChunk);
              final nowMs = DateTime.now().millisecondsSinceEpoch;
              if (!stillViewingTarget) continue;
              if (streamMsgId == null) {
                _stopWaitingTimers();
                streamMsgId = 'stream-$nowMs';
                _activeStreamMsgId = streamMsgId;
                _streamingText.value = buf.toString();
                _lastStreamUiMs = nowMs;
                setState(() {
                  _takingLong = false;
                  _messages.add(
                    ChatMessageModel(
                      id: streamMsgId!,
                      role: 'assistant',
                      content: '',
                      isIncognito: _incognito,
                      createdAt: DateTime.now().toIso8601String(),
                    ),
                  );
                });
                _scrollToBottom(throttled: true);
              } else if (nowMs - _lastStreamUiMs >= 100) {
                _lastStreamUiMs = nowMs;
                _streamingText.value = buf.toString();
                _scrollToBottom(throttled: true);
              }
            } else if (ev.type == 'done' && ev.doneResult != null) {
              _streamingText.value = buf.toString();
              res = ev.doneResult;
            }
          }
          if (streamMsgId != null && res == null) {
            _streamingText.value = buf.toString();
          }
        } catch (e) {
          if (cancelToken.isCancelled || e is ApiCancelledException) {
            rethrow;
          }
          // If stream fails before receiving text chunks, fall back transparently to /chat
          if (streamMsgId == null) {
            res = null;
          } else {
            rethrow;
          }
        }
      }

      if (cancelToken.isCancelled) {
        throw ApiCancelledException();
      }
      res ??= await widget.apiClient.sendChat(
        userId: widget.user.id,
        message: text,
        threadId: targetThreadId,
        isIncognito: _incognito,
        notificationsReady: _hasNotificationChannel,
        clientRequestId: item.clientRequestId,
        imageBase64: imageB64,
        imageMimeType: imageB64 != null ? imageMime : null,
        audioBase64: voiceAudio?.base64Data,
        audioMimeType: voiceAudio?.mimeType,
      );
      if (cancelToken.isCancelled) {
        throw ApiCancelledException();
      }

      final activeTurnReminders = [
        ...res.createdReminders,
        ...res.updatedReminders,
      ];
      for (final rem in activeTurnReminders) {
        final parsed = DateTime.tryParse(rem.dueAt);
        if (parsed != null) {
          await NotificationService.instance.scheduleReminder(
            reminderId: rem.id,
            title: rem.title,
            dueAt: parsed,
            notes: rem.notes,
          );
        }
      }
      for (final delId in res.deletedReminderIds) {
        await NotificationService.instance.cancelReminder(delId);
      }

      if (activeTurnReminders.isNotEmpty ||
          res.deletedReminderIds.isNotEmpty ||
          res.savedMemories.isNotEmpty) {
        widget.onRemindersOrMemoriesUpdated();
      }

      if (mounted) {
        final finalRes = res;
        final emailSentCount = finalRes.emailNotifications
            .where((e) => e['sent'] == true)
            .length;
        if (emailSentCount > 0) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('تم حفظ التذكير وإرسال إشعار على Gmail ✅'),
            ),
          );
        }
        ChatMessageModel? replyForPrefetch;
        setState(() {
          _upsertThreadFromTurn(
            finalRes,
            fallbackThreadId: targetThreadId,
            userPrompt: text,
            replyText: finalRes.reply,
          );
          final resolvedTid = finalRes.threadId ?? targetThreadId;
          final viewingThisThread =
              _activeThreadId == null ||
              resolvedTid == null ||
              _activeThreadId == resolvedTid;
          if (!viewingThisThread) return;

          final userIdx = _messages.indexWhere((m) => m.id == userMsgId);
          if (userIdx >= 0) {
            _messages[userIdx] = _messages[userIdx].copyWith(
              deliveryState: 'sent',
              sendFailed: false,
            );
          }
          for (final u in finalRes.updatedReminders) {
            _editedRemindersById[u.id] = u;
          }
          for (final delId in finalRes.deletedReminderIds) {
            _cancelledReminderIds.add(delId);
          }
          _activeCrisisCard = finalRes.crisisSupport;
          final persistedMsg = ChatMessageModel(
            id: 'reply-${DateTime.now().millisecondsSinceEpoch}',
            role: 'assistant',
            content: finalRes.reply,
            isIncognito: finalRes.isIncognito,
            createdAt: DateTime.now().toIso8601String(),
            crisisSupport: finalRes.crisisSupport,
            createdReminders: [
              ...finalRes.createdReminders,
              ...finalRes.updatedReminders,
            ],
            startSuggestion: finalRes.startSuggestion,
            structuredActions: finalRes.structuredActions,
            detectedIntent: finalRes.detectedIntent,
            planDraft: finalRes.planDraft,
            recurrenceDraft: finalRes.recurrenceDraft,
            preferenceSuggestion: finalRes.preferenceSuggestion,
          );
          replyForPrefetch = persistedMsg;
          if (streamMsgId != null) {
            final idx = _messages.indexWhere((m) => m.id == streamMsgId);
            if (idx >= 0) {
              _messages[idx] = persistedMsg;
            } else {
              _messages.add(persistedMsg);
            }
          } else {
            _messages.add(persistedMsg);
          }
        });
        if (replyForPrefetch != null) {
          unawaited(_prefetchTts(replyForPrefetch!, gender: _voiceGender));
        }
        _scrollToBottom();
        if (!_firstChatTracked) {
          _firstChatTracked = true;
          unawaited(
            widget.apiClient.logFunnelEvent(
              eventName: 'first_chat_started',
              placement: 'chat',
              visitorId: widget.user.id,
              path: '/app/',
            ),
          );
        }
      }
    } on ApiCancelledException {
      _stopWaitingTimers();
      if (mounted) {
        setState(() {
          final userIdx = _messages.indexWhere((m) => m.id == userMsgId);
          if (_controller.text.trim().isEmpty &&
              text.isNotEmpty &&
              _streamingText.value.trim().isEmpty) {
            _controller.text = text;
            _controller.selection = TextSelection.collapsed(
              offset: _controller.text.length,
            );
          }
          if (_activeStreamMsgId != null) {
            final idx = _messages.indexWhere((m) => m.id == _activeStreamMsgId);
            if (idx >= 0) {
              final partial = _streamingText.value.trim();
              if (partial.isEmpty) {
                _messages.removeAt(idx);
                if (userIdx >= 0) {
                  _messages[userIdx] = _messages[userIdx].copyWith(
                    deliveryState: 'failed',
                    sendFailed: true,
                    failedDraftText: text,
                  );
                }
              } else {
                _messages[idx] = ChatMessageModel(
                  id: _messages[idx].id,
                  role: 'assistant',
                  content: '$partial\n\n(تم إيقاف البث)',
                  isIncognito: _incognito,
                  createdAt: _messages[idx].createdAt,
                );
                if (userIdx >= 0) {
                  _messages[userIdx] = _messages[userIdx].copyWith(
                    deliveryState: 'sent',
                  );
                }
              }
            }
          } else if (userIdx >= 0) {
            _messages[userIdx] = _messages[userIdx].copyWith(
              deliveryState: 'failed',
              sendFailed: true,
              failedDraftText: text,
            );
          }
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          final userIdx = _messages.indexWhere((m) => m.id == userMsgId);
          if (userIdx >= 0) {
            _messages[userIdx] = _messages[userIdx].copyWith(
              deliveryState: 'failed',
            );
          }
          if (_controller.text.trim().isEmpty && text.isNotEmpty) {
            _controller.text = text;
            _controller.selection = TextSelection.collapsed(
              offset: _controller.text.length,
            );
          }
          if (_activeStreamMsgId != null) {
            final idx = _messages.indexWhere((m) => m.id == _activeStreamMsgId);
            if (idx >= 0 && _streamingText.value.trim().isEmpty) {
              _messages.removeAt(idx);
            }
          }
          _messages.add(
            ChatMessageModel(
              id: 'err-${DateTime.now().millisecondsSinceEpoch}',
              role: 'assistant',
              content:
                  '${friendlyUiError(e, fallback: 'تعذر إرسال الرسالة، حاول مرة أخرى.')}\nتم الاحتفاظ بنصك للمحاولة مرة أخرى.',
              isIncognito: true,
              createdAt: DateTime.now().toIso8601String(),
              sendFailed: true,
              failedDraftText: text,
              clientRequestId: item.clientRequestId,
            ),
          );
        });
        _scrollToBottom();
      }
    } finally {
      _stopWaitingTimers();
      if (_activeStreamCancel == cancelToken) {
        _activeStreamCancel = null;
      }
      _activeStreamMsgId = null;
      if (mounted) {
        final hasQueued = !cancelToken.isCancelled && _sendQueue.isNotEmpty;
        setState(() {
          _sending = false;
          _takingLong = false;
        });
        if (hasQueued) {
          final next = _sendQueue.removeAt(0);
          unawaited(_dispatchTurn(next));
        }
      }
    }
  }

  Future<void> _openChatBreakdownEditor({
    required String msgId,
    required String taskTitle,
    String sourceType = 'chat',
    String? sourceId,
    List<TaskStepModel> initialSteps = const [],
  }) async {
    await showTaskBreakdownEditor(
      context: context,
      apiClient: widget.apiClient,
      userId: widget.user.id,
      taskTitle: taskTitle,
      sourceType: sourceType,
      sourceId: sourceId,
      initialSteps: initialSteps,
      onApprove: (approved) async {
        if (sourceType == 'daily_plan' && sourceId != null) {
          final updated = await widget.apiClient.saveDailyPlanItemSteps(
            userId: widget.user.id,
            itemId: sourceId,
            steps: approved,
          );
          if (mounted) {
            setState(() => _approvedBreakdownByMsgId[msgId] = updated);
          }
        } else if (sourceType == 'reminder' && sourceId != null) {
          final updatedRem = await widget.apiClient.saveReminderSteps(
            reminderId: sourceId,
            steps: approved,
          );
          if (mounted) {
            setState(() => _editedRemindersById[sourceId] = updatedRem);
          }
        } else {
          // Persist into existing daily_plan storage ONLY after explicit «اعتماد الخطوات».
          final curPlan = await widget.apiClient.getDailyPlan(widget.user.id);
          final nextItems = [
            ...curPlan.items,
            DailyPlanItemModel(
              planDate: curPlan.planDate,
              category: 'مهامي',
              details: taskTitle,
              steps: approved,
              position: curPlan.items.length,
            ),
          ];
          final savedDay = await widget.apiClient.saveDailyPlan(
            userId: widget.user.id,
            planDate: curPlan.planDate,
            items: nextItems,
            timezoneOffsetMinutes: DateTime.now().timeZoneOffset.inMinutes,
          );
          final match = savedDay.items.lastWhere(
            (e) => e.details == taskTitle,
            orElse: () => savedDay.items.last,
          );
          if (mounted) {
            setState(() => _approvedBreakdownByMsgId[msgId] = match);
          }
        }
        widget.onRemindersOrMemoriesUpdated();
      },
    );
  }

  Future<void> _toggleChatBreakdownStep(
    String msgId,
    int stepIdx,
    bool nextDone,
  ) async {
    final item = _approvedBreakdownByMsgId[msgId];
    if (item == null || item.id == null) return;
    if (stepIdx < 0 || stepIdx >= item.steps.length) return;
    final nextSteps = [
      for (int i = 0; i < item.steps.length; i++)
        i == stepIdx ? item.steps[i].copyWith(isDone: nextDone) : item.steps[i],
    ];
    final updated = await widget.apiClient.saveDailyPlanItemSteps(
      userId: widget.user.id,
      itemId: item.id!,
      steps: nextSteps,
    );
    if (!mounted) return;
    setState(() => _approvedBreakdownByMsgId[msgId] = updated);
    widget.onRemindersOrMemoriesUpdated();
    final allDone = nextSteps.isNotEmpty && nextSteps.every((s) => s.isDone);
    if (allDone && !updated.isDone && mounted) {
      final confirmParent = await askCompleteParentTaskAfterAllSteps(
        context,
        updated.details,
      );
      if (confirmParent && mounted) {
        final toggled = await widget.apiClient.toggleDailyPlanItemDone(
          userId: widget.user.id,
          itemId: item.id!,
          isDone: true,
        );
        if (mounted) {
          setState(() => _approvedBreakdownByMsgId[msgId] = toggled);
          widget.onRemindersOrMemoriesUpdated();
        }
      }
    }
  }

  Future<void> _toggleInlineReminderStep(
    ReminderModel rem,
    int stepIdx,
    bool nextDone,
  ) async {
    if (stepIdx < 0 || stepIdx >= rem.steps.length) return;
    final nextSteps = [
      for (int i = 0; i < rem.steps.length; i++)
        i == stepIdx ? rem.steps[i].copyWith(isDone: nextDone) : rem.steps[i],
    ];
    final updated = await widget.apiClient.saveReminderSteps(
      reminderId: rem.id,
      steps: nextSteps,
    );
    if (!mounted) return;
    setState(() => _editedRemindersById[rem.id] = updated);
    widget.onRemindersOrMemoriesUpdated();
    final allDone = nextSteps.isNotEmpty && nextSteps.every((s) => s.isDone);
    if (allDone && rem.status != 'done' && mounted) {
      final confirmDone = await askCompleteParentTaskAfterAllSteps(
        context,
        rem.title,
      );
      if (confirmDone && mounted) {
        await _handleInlineReminderAction(rem, 'done');
      }
    }
  }

  Future<void> _startFocusFromSuggestionCard(
    ChatMessageModel msg,
    StartSuggestionModel suggestion,
    int chosenMins,
  ) async {
    final breakdownItem = _approvedBreakdownByMsgId[msg.id];
    if (breakdownItem != null && breakdownItem.steps.isNotEmpty) {
      await showFocusSessionSheet(
        context: context,
        focusController: _effectiveFocusController,
        apiClient: widget.apiClient,
        userId: widget.user.id,
        initialTaskTitle: suggestion.taskTitle,
        sourceType: 'daily_plan',
        sourceId: breakdownItem.id,
        taskSteps: breakdownItem.steps,
        initialMinutes: chosenMins,
        notificationsEnabled: _hasNotificationChannel,
        onEnableNotificationsRequested: widget.onEnableNotificationsRequested,
      );
      return;
    }
    if (_startingFocusMsgIds.contains(msg.id)) return;
    if (_effectiveFocusController.hasActiveOrPaused) {
      await showFocusSessionSheet(
        context: context,
        focusController: _effectiveFocusController,
        apiClient: widget.apiClient,
        userId: widget.user.id,
        notificationsEnabled: _hasNotificationChannel,
        onEnableNotificationsRequested: widget.onEnableNotificationsRequested,
      );
      return;
    }
    setState(() {
      _failedFocusMsgIds.remove(msg.id);
      _startingFocusMsgIds.add(msg.id);
    });
    try {
      await _effectiveFocusController.startSession(
        taskTitle: suggestion.taskTitle,
        durationMinutes: chosenMins,
        sourceType: suggestion.sourceType,
        sourceId: suggestion.sourceId ?? msg.id,
        stepText: suggestion.stepText.isNotEmpty ? suggestion.stepText : null,
      );
      if (!mounted) return;
      await showFocusSessionSheet(
        context: context,
        focusController: _effectiveFocusController,
        apiClient: widget.apiClient,
        userId: widget.user.id,
        notificationsEnabled: _hasNotificationChannel,
        onEnableNotificationsRequested: widget.onEnableNotificationsRequested,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _failedFocusMsgIds.add(msg.id));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            friendlyUiError(
              e,
              fallback: 'تعذر بدء جلسة التركيز الآن، حاول مرة أخرى.',
            ),
          ),
          action: SnackBarAction(
            label: 'إعادة المحاولة',
            onPressed: () =>
                _startFocusFromSuggestionCard(msg, suggestion, chosenMins),
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _startingFocusMsgIds.remove(msg.id));
      }
    }
  }

  Future<void> _pickCustomFocusMinutes(
    String msgId,
    int currentMins,
  ) async {
    final picked = await showDialog<int>(
      context: context,
      builder: (_) => _CustomMinutesDialog(initialMinutes: currentMins),
    );
    if (picked != null && mounted) {
      setState(() => _suggestionMinutesByMsgId[msgId] = picked);
    }
  }

  void _scrollToBottom({bool throttled = false}) {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (throttled && nowMs - _lastScrollMs < 180) return;
    _lastScrollMs = nowMs;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final maxExtent = _scrollController.position.maxScrollExtent;
      final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
      if (throttled || reduceMotion) {
        _scrollController.jumpTo(maxExtent);
      } else {
        _scrollController.animateTo(
          maxExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  bool _claimsReminderSaved(String text) {
    return RegExp(
      r"(?:تم\s+(?:حفظ|تسجيل|إضافة|ضبط|تثبيت)\s+(?:ال)?تذكير|حفظت\s*(?:لك|لكِ)?\s*(?:ال)?تذكير|سجلت\s*(?:لك|لكِ)?\s*(?:ال)?تذكير|I(?:'ve| have)\s+(?:set|saved|created|scheduled)\s+(?:a|the|your)\s+reminder)",
      caseSensitive: false,
    ).hasMatch(text);
  }

  bool _isLongAssistantReply(ChatMessageModel msg) {
    if (msg.role == 'user' ||
        msg.id.startsWith('stream-') ||
        msg.id.startsWith('err-')) {
      return false;
    }
    return shouldCollapseAssistantReply(msg.content);
  }

  String _buildShortPreview(String raw) => buildCoherentReplyPreview(raw);

  Future<void> _promptAndEnableNotifications() async {
    final cb = widget.onEnableNotificationsRequested;
    if (cb == null) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تفعيل إشعارات التذكيرات 🔔'),
        content: const Text(
          'عند تفعيل الإشعارات، هيوصلك تنبيه في وقت التذكير بالضبط حتى لو قفلت المتصفح أو التطبيق.\nيمكنك الرفض الآن دون التأثير على باقي الميزات.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('ليس الآن'),
          ),
          ElevatedButton(
            onPressed: () async {
              // Call callback before closing so browser permission prompt stays inside click gesture
              final futureOk = cb();
              Navigator.pop(ctx);
              final ok = await futureOk;
              if (mounted && ok) {
                setState(() => _pushGrantedLocal = true);
              }
            },
            child: const Text('تفعيل الإشعارات'),
          ),
        ],
      ),
    );
  }

  Future<void> _editChatReminder(ReminderModel rem) async {
    final titleCtrl = TextEditingController(text: rem.title);
    DateTime pickedLocal =
        DateTime.tryParse(rem.dueAt)?.toLocal() ??
            DateTime.now().add(const Duration(minutes: 10));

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
                    decoration: const InputDecoration(
                      labelText: 'عنوان المهمة',
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      ActionChip(
                        label: const Text('+10 دقائق'),
                        onPressed: () => setDialogState(
                          () => pickedLocal =
                              DateTime.now().add(const Duration(minutes: 10)),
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
      widget.onRemindersOrMemoriesUpdated();
      if (mounted) {
        setState(() => _editedRemindersById[rem.id] = updated);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم تعديل موعد التذكير بنجاح ✅')),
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

  Future<void> _cancelChatReminder(ReminderModel rem) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('إلغاء التذكير'),
        content: Text('هل تريد إلغاء التذكير "${rem.title}"؟'),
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
            child: const Text('إلغاء التذكير'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    try {
      await widget.apiClient.deleteReminder(rem.id);
      widget.onRemindersOrMemoriesUpdated();
      if (mounted) {
        setState(() => _cancelledReminderIds.add(rem.id));
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم إلغاء التذكير.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyUiError(e, fallback: 'تعذر إلغاء التذكير.'))),
        );
      }
    }
  }

  Future<void> _handleInlineReminderAction(
    ReminderModel rem,
    String action, {
    int snoozeMinutes = 30,
  }) async {
    try {
      final res = await widget.apiClient.reminderAction(
        reminderId: rem.id,
        action: action,
        snoozeMinutes: snoozeMinutes,
      );
      final updated = res['reminder'];
      if (action == 'done') {
        await NotificationService.instance.cancelReminder(rem.id);
      } else if (action == 'snooze' && updated is ReminderModel) {
        final targetDt = DateTime.tryParse(updated.dueAt);
        if (targetDt != null) {
          await NotificationService.instance.scheduleReminder(
            reminderId: updated.id,
            title: updated.title,
            dueAt: targetDt.toLocal(),
            notes: updated.notes,
          );
        }
      }
      widget.onRemindersOrMemoriesUpdated();
      if (mounted && updated is ReminderModel) {
        setState(() => _editedRemindersById[rem.id] = updated);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              action == 'done'
                  ? 'تم إنجاز «${updated.title}» ✅'
                  : 'تم تأجيل «${updated.title}» لمدة $snoozeMinutes دقيقة ⏰',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              friendlyUiError(e, fallback: 'تعذر تحديث حالة التذكير.'),
            ),
          ),
        );
      }
    }
  }

  Widget _buildChatReminderCard(ReminderModel rawRem) {
    final p = AppTheme.of(context);
    final isCancelled = _cancelledReminderIds.contains(rawRem.id);
    final rem = _editedRemindersById[rawRem.id] ?? rawRem;

    if (isCancelled) {
      return Container(
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: p.cardElevated.withValues(alpha: 0.7),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: p.borderSubtle),
        ),
        child: Row(
          children: [
            Icon(Icons.event_busy_rounded, size: 17, color: p.textMuted),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'تم إلغاء التذكير: ${rem.title}',
                style: TextStyle(
                  fontSize: 12,
                  color: p.textMuted,
                  decoration: TextDecoration.lineThrough,
                ),
              ),
            ),
          ],
        ),
      );
    }

    final notifOk = _hasNotificationChannel;
    final isDone = rem.status == 'done';
    final isSnoozed = rem.status == 'snoozed';
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: p.cardElevated,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: (isDone ? p.teal : p.primary).withValues(alpha: 0.32),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                isDone ? Icons.check_circle_rounded : Icons.alarm_on_rounded,
                color: isDone ? p.teal : p.primary,
                size: 18,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  isDone
                      ? 'تم إنجاز التذكير'
                      : (isSnoozed ? 'تذكير مؤجل' : 'تأكيد التذكير'),
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: isDone ? p.teal : p.primary,
                  ),
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'أضف لتقويم Google',
                icon: Icon(
                  Icons.event_available_rounded,
                  size: 18,
                  color: p.textMuted,
                ),
                onPressed: () => launchUrl(
                  buildGoogleCalendarEventUri(
                    title: rem.title,
                    dueAtIso: rem.dueAt,
                    notes: rem.notes,
                  ),
                  mode: LaunchMode.externalApplication,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: 'المهمة: ',
                  style: TextStyle(color: p.textMuted, fontSize: 12.5),
                ),
                TextSpan(
                  text: rem.title,
                  style: TextStyle(
                    color: p.textPrimary,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    decoration: isDone ? TextDecoration.lineThrough : null,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: 'الموعد: ',
                  style: TextStyle(color: p.textMuted, fontSize: 12.5),
                ),
                TextSpan(
                  text: formatReminderCardTime(rem.dueAt),
                  style: TextStyle(
                    color: p.teal,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Icon(
                notifOk
                    ? Icons.notifications_active_rounded
                    : Icons.notifications_paused_rounded,
                size: 15,
                color: notifOk ? p.teal : p.amberGlow,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'حالة التنبيه: ${notifOk ? "مفعّل" : "يحتاج إذن الإشعارات"}',
                  style: TextStyle(
                    fontSize: 12,
                    color: notifOk ? p.teal : p.amberGlow,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (!notifOk && widget.onEnableNotificationsRequested != null)
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  ),
                  onPressed: _promptAndEnableNotifications,
                  child: Text(
                    'تفعيل الآن',
                    style: TextStyle(fontSize: 11.5, color: p.primary),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              if (!isDone) ...[
                FilledButton.icon(
                  onPressed: () => _handleInlineReminderAction(rem, 'done'),
                  style: FilledButton.styleFrom(
                    backgroundColor: p.teal,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    visualDensity: VisualDensity.compact,
                  ),
                  icon: const Icon(Icons.check_rounded, size: 15),
                  label: const Text('تمت', style: TextStyle(fontSize: 12)),
                ),
                OutlinedButton.icon(
                  onPressed: () => _handleInlineReminderAction(
                    rem,
                    'snooze',
                    snoozeMinutes: 30,
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: p.amberGlow,
                    side: BorderSide(color: p.amberGlow.withValues(alpha: 0.45)),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    visualDensity: VisualDensity.compact,
                  ),
                  icon: const Icon(Icons.snooze_rounded, size: 15),
                  label: const Text('تأجيل', style: TextStyle(fontSize: 12)),
                ),
              ],
              OutlinedButton.icon(
                onPressed: () => _editChatReminder(rem),
                style: OutlinedButton.styleFrom(
                  foregroundColor: p.textPrimary,
                  side: BorderSide(color: p.borderStrong),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  visualDensity: VisualDensity.compact,
                ),
                icon: const Icon(Icons.edit_calendar_rounded, size: 15),
                label: const Text('تعديل الموعد', style: TextStyle(fontSize: 12)),
              ),
              OutlinedButton.icon(
                onPressed: () => showHelpMeStartSheet(
                  context: context,
                  apiClient: widget.apiClient,
                  userId: widget.user.id,
                  focusController: _effectiveFocusController,
                  initialTaskTitle: rem.title,
                  sourceType: 'reminder',
                  sourceId: rem.id,
                  notificationsEnabled: _hasNotificationChannel,
                  onEnableNotificationsRequested:
                      widget.onEnableNotificationsRequested,
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: p.primary,
                  side: BorderSide(color: p.primary.withValues(alpha: 0.35)),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  visualDensity: VisualDensity.compact,
                ),
                icon: const Icon(Icons.bolt_rounded, size: 15),
                label: const Text('ساعدني أبدأ', style: TextStyle(fontSize: 12)),
              ),
              OutlinedButton.icon(
                onPressed: () => _openChatBreakdownEditor(
                  msgId: 'rem-${rem.id}',
                  taskTitle: rem.title,
                  sourceType: 'reminder',
                  sourceId: rem.id,
                  initialSteps: rem.steps,
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: p.textPrimary,
                  side: BorderSide(color: p.borderStrong),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  visualDensity: VisualDensity.compact,
                ),
                icon: const Icon(Icons.splitscreen_rounded, size: 15),
                label: Text(
                  rem.steps.isNotEmpty
                      ? 'الخطوات (${rem.doneStepsCount}/${rem.steps.length})'
                      : 'قسّم المهمة',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
              TextButton.icon(
                onPressed: () => _cancelChatReminder(rem),
                style: TextButton.styleFrom(
                  foregroundColor: p.danger,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  visualDensity: VisualDensity.compact,
                ),
                icon: const Icon(Icons.cancel_outlined, size: 15),
                label: const Text('إلغاء', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
          if (rem.steps.isNotEmpty)
            TaskStepsChecklistWidget(
              steps: rem.steps,
              onToggleStep: isDone
                  ? null
                  : (sIdx, nextDone) =>
                      _toggleInlineReminderStep(rem, sIdx, nextDone),
              onEditSteps: isDone
                  ? null
                  : () => _openChatBreakdownEditor(
                        msgId: 'rem-${rem.id}',
                        taskTitle: rem.title,
                        sourceType: 'reminder',
                        sourceId: rem.id,
                        initialSteps: rem.steps,
                      ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = AppTheme.of(context);
    final screenW = MediaQuery.sizeOf(context).width;
    final bubbleMaxWidth =
        screenW >= 860 ? 520.0 : (screenW * 0.80).clamp(240.0, 480.0);

    return LayoutBuilder(
      builder: (context, constraints) {
        final showDesktopSidebar = constraints.maxWidth >= 860;
        return Row(
          children: [
            if (showDesktopSidebar && _sidebarOpen)
              Container(
                width: 256,
                decoration: BoxDecoration(
                  color: p.surfaceElevated.withValues(alpha: p.isDark ? 0.88 : 0.94),
                  border: Border(
                    left: BorderSide(color: p.borderSubtle),
                  ),
                ),
                child: _ChatTopicsSidebarPanel(
                  threads: _threads,
                  activeThreadId: _activeThreadId,
                  creatingThread: _creatingThread,
                  onNewChat: _createNewChatThread,
                  onSelectThread: _selectThread,
                  onRenameThread: _renameThreadDialog,
                  onDeleteThread: _deleteThreadConfirmed,
                ),
              ),
            Expanded(
              child: _buildChatCanvas(
                p,
                screenW,
                bubbleMaxWidth,
                showDesktopSidebar: showDesktopSidebar,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildChatCanvas(
    AppPalette p,
    double screenW,
    double bubbleMaxWidth, {
    required bool showDesktopSidebar,
  }) {
    final currentThread = _activeThread;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: p.canvasBg.withValues(alpha: p.isDark ? 0.52 : 0.42),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 800),
          child: Column(
            children: [
              Container(
                decoration: BoxDecoration(
                  color: p.surfaceElevated.withValues(alpha: p.isDark ? 0.56 : 0.84),
                  border: Border(
                    bottom: BorderSide(color: p.borderSubtle),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                      child: Row(
                        children: [
                          if (showDesktopSidebar) ...[
                            IconButton(
                              onPressed: () =>
                                  setState(() => _sidebarOpen = !_sidebarOpen),
                              tooltip: _sidebarOpen
                                  ? 'إخفاء قائمة المحادثات'
                                  : 'عرض قائمة المحادثات',
                              icon: Icon(
                                Icons.view_sidebar_outlined,
                                size: 20,
                                color: p.textMuted,
                              ),
                              visualDensity: VisualDensity.compact,
                            ),
                            const SizedBox(width: 4),
                          ],
                          AiCompanionOrb(size: 38, roastingMode: _isRoasting),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'أهلاً ${widget.user.displayName} 👋',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w800,
                                    color: p.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 1),
                                Text(
                                  _incognito
                                      ? 'الوضع المتخفي مفعّل (بدون حفظ)'
                                      : _isRoasting
                                          ? 'وضع العصبي 🔥 شغّال'
                                          : currentThread != null &&
                                                  currentThread.title.isNotEmpty
                                              ? 'الموضوع: ${currentThread.title}'
                                              : 'ما أول إنجاز نبدأ به اليوم؟',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: _incognito || _isRoasting
                                        ? p.amberGlow
                                        : p.textMuted,
                                    fontSize: 11.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton.icon(
                            onPressed: _openCustomizerSheet,
                            style: OutlinedButton.styleFrom(
                              foregroundColor: p.textPrimary,
                              backgroundColor: p.surfaceElevated,
                              side: BorderSide(color: p.borderSubtle),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(999),
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 7,
                              ),
                              visualDensity: VisualDensity.compact,
                            ),
                            icon: Icon(
                              Icons.tune_rounded,
                              size: 16,
                              color: p.primary,
                            ),
                            label: const Text(
                              'تخصيص المساعد',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (!showDesktopSidebar || !_sidebarOpen)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                        child: Row(
                          children: [
                            Expanded(
                              child: InkWell(
                                borderRadius: BorderRadius.circular(10),
                                onTap: showDesktopSidebar
                                    ? () => setState(() => _sidebarOpen = true)
                                    : _openThreadsSheet,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    color: p.cardSurface,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(color: p.borderSubtle),
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.forum_outlined,
                                        size: 15,
                                        color: p.primary,
                                      ),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: Text(
                                          currentThread != null &&
                                                  currentThread.title.isNotEmpty
                                              ? currentThread.title
                                              : 'المحادثات (${_threads.length})',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color: p.textPrimary,
                                          ),
                                        ),
                                      ),
                                      Icon(
                                        Icons.keyboard_arrow_down_rounded,
                                        size: 17,
                                        color: p.textMuted,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            FilledButton.icon(
                              onPressed:
                                  _creatingThread ? null : _createNewChatThread,
                              style: FilledButton.styleFrom(
                                backgroundColor: p.primary,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                visualDensity: VisualDensity.compact,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              icon: const Icon(Icons.add_rounded, size: 16),
                              label: const Text(
                                'جديدة',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                      child: SizedBox(
                        width: double.infinity,
                        child: Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          runSpacing: 2,
                          children: [
                            Text(
                              'اقتراحات سريعة',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: p.textMuted,
                              ),
                            ),
                            TextButton.icon(
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                foregroundColor: p.primary,
                              ),
                              onPressed: () => setState(
                                  () => _showQuickChips = !_showQuickChips),
                              icon: Icon(
                                _showQuickChips
                                    ? Icons.expand_less_rounded
                                    : Icons.expand_more_rounded,
                                size: 16,
                              ),
                              label: Text(
                                _showQuickChips
                                    ? 'إخفاء الاقتراحات'
                                    : 'عرض الاقتراحات',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (_showQuickChips)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: SizedBox(
                          height: 40,
                          child: ListView(
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            children: [
                              _QuickChip(
                                label: 'ساعدني أبدأ ⚡',
                                onTap: () => showHelpMeStartSheet(
                                  context: context,
                                  apiClient: widget.apiClient,
                                  userId: widget.user.id,
                                  focusController: _effectiveFocusController,
                                  notificationsEnabled: _hasNotificationChannel,
                                  onEnableNotificationsRequested:
                                      widget.onEnableNotificationsRequested,
                                ),
                              ),
                              const SizedBox(width: 8),
                              _QuickChip(
                                label: 'فكرني بكرة الساعة 8 أذاكر',
                                onTap: () =>
                                    _send('فكرني بكرة الساعة 8 أذاكر'),
                              ),
                              const SizedBox(width: 8),
                              _QuickChip(
                                label: 'رتب لي يومي',
                                onTap: () => _send(
                                    'أنا مضغوط النهارده، ساعدني أرتب يومي'),
                              ),
                              const SizedBox(width: 8),
                              _QuickChip(
                                label: 'شجعني على طريقتك 😂',
                                onTap: () => _send(
                                    'مكسل أذاكر ومش عايز أعمل حاجة، شجعني على طريقتك'),
                              ),
                              const SizedBox(width: 8),
                              _QuickChip(
                                label: 'بتتذكر عني إيه؟',
                                onTap: () =>
                                    _send('إيه الحاجات اللي فاكرها عني؟'),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
        ResumeFocusCard(
          controller: _effectiveFocusController,
          onOpenSheet: () => showFocusSessionSheet(
            context: context,
            focusController: _effectiveFocusController,
            apiClient: widget.apiClient,
            userId: widget.user.id,
            notificationsEnabled: _hasNotificationChannel,
            onEnableNotificationsRequested:
                widget.onEnableNotificationsRequested,
          ),
        ),
        if (_activeCrisisCard != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Card(
              color: AppTheme.danger.withValues(alpha: 0.16),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _activeCrisisCard!.title,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(_activeCrisisCard!.message),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      children: _activeCrisisCard!.actions.map((act) {
                        final phone = act['phone'] as String?;
                        final url = act['url'] as String?;
                        return ActionChip(
                          label: Text(act['label'].toString()),
                          onPressed: () {
                            if (phone != null) {
                              launchUrl(Uri.parse('tel:$phone'));
                            } else if (url != null) {
                              launchUrl(Uri.parse(url));
                            }
                          },
                        );
                      }).toList(),
                    ),
                  ],
                ),
              ),
            ),
          ),
        Expanded(
          child: _loadingHistory
              ? const Center(child: CircularProgressIndicator())
              : (_messages.isEmpty && !_sending)
                  ? Center(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(20),
                        child: GlassCard(
                          glowColor: p.primary,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 22,
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              AiCompanionOrb(
                                size: 74,
                                showSpeechDots: true,
                                roastingMode: _isRoasting,
                              ),
                              const SizedBox(height: 14),
                              Text(
                                'نحوّل الكلام إلى خطوة عملية واضحة.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: p.textPrimary,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  height: 1.45,
                                ),
                              ),
                              const SizedBox(height: 14),
                              Wrap(
                                spacing: 10,
                                runSpacing: 8,
                                alignment: WrapAlignment.center,
                                children: [
                                  FilledButton.icon(
                                    onPressed: () {
                                      _composerFocusNode.requestFocus();
                                    },
                                    icon: const Icon(
                                      Icons.chat_bubble_outline_rounded,
                                      size: 18,
                                    ),
                                    label: const Text('ابدأ المحادثة الآن'),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: () => showHelpMeStartSheet(
                                      context: context,
                                      apiClient: widget.apiClient,
                                      userId: widget.user.id,
                                      focusController:
                                          _effectiveFocusController,
                                      notificationsEnabled:
                                          _hasNotificationChannel,
                                      onEnableNotificationsRequested: widget
                                          .onEnableNotificationsRequested,
                                    ),
                                    icon: const Icon(
                                      Icons.timer_outlined,
                                      size: 18,
                                    ),
                                    label: const Text('جلسة تركيز'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    )
                  : ListView.builder(
                      controller: _scrollController,
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      cacheExtent: 300,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      itemCount: _messages.length + (_sending ? 1 : 0),
                      itemBuilder: (context, idx) {
                        if (_sending && idx == _messages.length) {
                          return RepaintBoundary(
                            child: _TypingIndicatorBubble(
                              takingLong: _takingLong,
                              tipText: _kWaitingTipsAndFacts[_tipIndex],
                              maxWidth: bubbleMaxWidth,
                              onCancel: _cancelActiveTurn,
                            ),
                          );
                        }
                        final msg = _messages[idx];
                        final isUser = msg.role == 'user';
                        final isStreamingMsg = msg.id == _activeStreamMsgId;
                        final canCollapse =
                            !isStreamingMsg && _isLongAssistantReply(msg);
                        final isExpanded = _expandedMsgIds.contains(msg.id);
                        final displayedText = (canCollapse && !isExpanded)
                            ? _buildShortPreview(msg.content)
                            : msg.content;
                        return RepaintBoundary(
                          key: ValueKey(msg.id),
                          child: Semantics(
                            container: true,
                            explicitChildNodes: true,
                            child: Align(
                              alignment: isUser
                                  ? AlignmentDirectional.centerEnd
                                  : AlignmentDirectional.centerStart,
                              child: Container(
                                margin: const EdgeInsets.symmetric(vertical: 6),
                                padding: const EdgeInsets.all(14),
                                constraints: BoxConstraints(maxWidth: bubbleMaxWidth),
                                decoration: BoxDecoration(
                                  color: isUser ? p.userBubbleBg : p.aiBubbleBg,
                                  borderRadius: BorderRadiusDirectional.only(
                                    topStart: const Radius.circular(20),
                                    topEnd: const Radius.circular(20),
                                    bottomStart: Radius.circular(isUser ? 20 : 6),
                                    bottomEnd: Radius.circular(isUser ? 6 : 20),
                                  ),
                                  border: isUser
                                      ? null
                                      : Border.all(color: p.borderSubtle),
                                  boxShadow: [
                                    BoxShadow(
                                      color: isUser
                                          ? p.primary.withValues(alpha: 0.22)
                                          : p.shadowColor,
                                      blurRadius: 12,
                                      offset: const Offset(0, 4),
                                    ),
                                  ],
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (msg.localImageBytes != null) ...[
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(12),
                                      child: Image.memory(
                                        msg.localImageBytes!,
                                        width: 220,
                                        fit: BoxFit.cover,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                  ] else if (msg.mediaType == 'image')
                                    Padding(
                                      padding: const EdgeInsets.only(bottom: 4),
                                      child: Text(
                                        '📷 صورة مرفقة',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: isUser
                                              ? p.userBubbleText.withValues(alpha: 0.9)
                                              : p.teal,
                                        ),
                                      ),
                                    ),
                                  isStreamingMsg
                                      ? ValueListenableBuilder<String>(
                                          valueListenable: _streamingText,
                                          builder: (context, liveText, _) =>
                                              Text(
                                                liveText,
                                                style: TextStyle(
                                                  height: 1.45,
                                                  color: p.aiBubbleText,
                                                ),
                                              ),
                                        )
                                      : _FormattedChatText(
                                          content: displayedText,
                                          textColor: isUser
                                              ? p.userBubbleText
                                              : p.aiBubbleText,
                                        ),
                                  if (isUser && msg.deliveryState.isNotEmpty) ...[
                                    const SizedBox(height: 6),
                                    _UserDeliveryStatusBadge(
                                      state: msg.deliveryState,
                                      textColor: p.userBubbleText,
                                    ),
                                  ],
                                  if (canCollapse)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 6),
                                      child: TextButton.icon(
                                        style: TextButton.styleFrom(
                                          visualDensity: VisualDensity.compact,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 2,
                                          ),
                                          foregroundColor: p.primary,
                                        ),
                                        onPressed: () {
                                          setState(() {
                                            if (isExpanded) {
                                              _expandedMsgIds.remove(msg.id);
                                            } else {
                                              _expandedMsgIds.add(msg.id);
                                            }
                                          });
                                        },
                                        icon: Icon(
                                          isExpanded
                                              ? Icons.expand_less_rounded
                                              : Icons.expand_more_rounded,
                                          size: 16,
                                        ),
                                        label: Text(
                                          isExpanded
                                              ? 'إخفاء التفاصيل'
                                              : 'اعرض التفاصيل',
                                          style: const TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    ),
                                  if (!isUser && msg.startSuggestion != null) ...[
                                    const SizedBox(height: 10),
                                    Builder(
                                      builder: (ctx) {
                                        final suggestion = msg.startSuggestion!;
                                        final suggestedMins =
                                            suggestion.suggestedMinutes;
                                        final chosenMins =
                                            _suggestionMinutesByMsgId[msg.id] ??
                                                suggestedMins;
                                        final availableMins =
                                            suggestion.availableMinutes;
                                        final startingThis =
                                            _startingFocusMsgIds
                                                .contains(msg.id);
                                        final failedThis =
                                            _failedFocusMsgIds.contains(msg.id);
                                        final presetMins = ({
                                          5,
                                          10,
                                          25,
                                          if (suggestedMins >= 2) suggestedMins,
                                          if (chosenMins >= 2) chosenMins,
                                        }.toList()
                                          ..sort());
                                        final statusLabel = startingThis
                                            ? 'جارٍ البدء…'
                                            : failedThis
                                                ? 'تعذر البدء'
                                                : 'جاهز للبدء';
                                        final statusColor = failedThis
                                            ? p.danger
                                            : (startingThis
                                                ? p.amberGlow
                                                : p.teal);

                                        return Semantics(
                                          container: true,
                                          explicitChildNodes: true,
                                          child: Container(
                                            padding: const EdgeInsets.all(12),
                                            decoration: BoxDecoration(
                                              color: p.cardElevated,
                                              borderRadius:
                                                  BorderRadius.circular(14),
                                              border: Border.all(
                                                color: (failedThis
                                                        ? p.danger
                                                        : p.primary)
                                                    .withValues(alpha: 0.32),
                                              ),
                                            ),
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.stretch,
                                              children: [
                                                Wrap(
                                                  spacing: 6,
                                                  runSpacing: 4,
                                                  crossAxisAlignment:
                                                      WrapCrossAlignment.center,
                                                  children: [
                                                    Container(
                                                      padding: const EdgeInsets
                                                          .symmetric(
                                                        horizontal: 8,
                                                        vertical: 3,
                                                      ),
                                                      decoration: BoxDecoration(
                                                        color: p.primary
                                                            .withValues(
                                                                alpha: 0.14),
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                                999),
                                                      ),
                                                      child: Text(
                                                        'إجراء: جلسة تركيز',
                                                        style: TextStyle(
                                                          fontSize: 11,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                          color: p.primary,
                                                        ),
                                                      ),
                                                    ),
                                                    Container(
                                                      padding: const EdgeInsets
                                                          .symmetric(
                                                        horizontal: 8,
                                                        vertical: 3,
                                                      ),
                                                      decoration: BoxDecoration(
                                                        color: statusColor
                                                            .withValues(
                                                                alpha: 0.12),
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                                999),
                                                      ),
                                                      child: Text(
                                                        'الحالة: $statusLabel',
                                                        style: TextStyle(
                                                          fontSize: 11,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                          color: statusColor,
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                                const SizedBox(height: 8),
                                                Text(
                                                  'المهمة: ${suggestion.taskTitle}',
                                                  style: TextStyle(
                                                    fontSize: 12.5,
                                                    fontWeight: FontWeight.w800,
                                                    color: p.primary,
                                                  ),
                                                ),
                                                if (suggestion
                                                    .stepText.isNotEmpty) ...[
                                                  const SizedBox(height: 4),
                                                  Text(
                                                    'الخطوة: ${suggestion.stepText}',
                                                    style: TextStyle(
                                                      fontSize: 13,
                                                      color: p.textPrimary,
                                                      height: 1.4,
                                                    ),
                                                  ),
                                                ],
                                                if (availableMins != null &&
                                                    availableMins !=
                                                        suggestedMins) ...[
                                                  const SizedBox(height: 6),
                                                  Text(
                                                    'عندك $availableMins د متاحة، والخطوة المقترحة $suggestedMins د',
                                                    style: TextStyle(
                                                      fontSize: 11.5,
                                                      color: p.textMuted,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                    ),
                                                  ),
                                                ],
                                                if (chosenMins !=
                                                    suggestedMins) ...[
                                                  const SizedBox(height: 4),
                                                  Text(
                                                    'المدة المختارة الآن $chosenMins د (المقترحة كانت $suggestedMins د)',
                                                    style: TextStyle(
                                                      fontSize: 11,
                                                      color: p.primary,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                    ),
                                                  ),
                                                ],
                                                if (!_hasNotificationChannel) ...[
                                                  const SizedBox(height: 6),
                                                  Text(
                                                    'ملاحظة: إشعارات المتصفح غير مفعّلة حالياً، ستتم متابعة المؤقت داخل الصفحة المفتوحة.',
                                                    style: TextStyle(
                                                      fontSize: 11,
                                                      color: p.amberGlow,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                    ),
                                                  ),
                                                ],
                                                const SizedBox(height: 8),
                                                Wrap(
                                                  spacing: 6,
                                                  runSpacing: 4,
                                                  crossAxisAlignment:
                                                      WrapCrossAlignment.center,
                                                  children: [
                                                    Text(
                                                      'المدة:',
                                                      style: TextStyle(
                                                        fontSize: 11.5,
                                                        color: p.textMuted,
                                                      ),
                                                    ),
                                                    for (final m in presetMins)
                                                      ChoiceChip(
                                                        visualDensity:
                                                            VisualDensity
                                                                .compact,
                                                        label: Text(
                                                          m == suggestedMins
                                                              ? '$m د (مقترحة)'
                                                              : '$m د',
                                                          style:
                                                              const TextStyle(
                                                            fontSize: 11,
                                                          ),
                                                        ),
                                                        selected:
                                                            chosenMins == m,
                                                        onSelected: (_) =>
                                                            setState(() {
                                                          _suggestionMinutesByMsgId[
                                                              msg.id] = m;
                                                        }),
                                                      ),
                                                    ActionChip(
                                                      visualDensity:
                                                          VisualDensity.compact,
                                                      label: const Text(
                                                        'مخصصة',
                                                        style: TextStyle(
                                                          fontSize: 11,
                                                        ),
                                                      ),
                                                      onPressed: () =>
                                                          _pickCustomFocusMinutes(
                                                        msg.id,
                                                        chosenMins,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                                const SizedBox(height: 8),
                                                Wrap(
                                                  spacing: 8,
                                                  runSpacing: 6,
                                                  children: [
                                                    FilledButton.icon(
                                                      style: FilledButton
                                                          .styleFrom(
                                                        visualDensity:
                                                            VisualDensity
                                                                .compact,
                                                      ),
                                                      onPressed: startingThis
                                                          ? null
                                                          : () =>
                                                              _startFocusFromSuggestionCard(
                                                                msg,
                                                                suggestion,
                                                                chosenMins,
                                                              ),
                                                      icon: startingThis
                                                          ? const SizedBox(
                                                              width: 14,
                                                              height: 14,
                                                              child:
                                                                  CircularProgressIndicator(
                                                                strokeWidth: 2,
                                                              ),
                                                            )
                                                          : const Icon(
                                                              Icons
                                                                  .play_arrow_rounded,
                                                              size: 16,
                                                            ),
                                                      label: Text(
                                                        startingThis
                                                            ? 'جارٍ البدء...'
                                                            : 'ابدأ جلسة تركيز ($chosenMins د)',
                                                      ),
                                                    ),
                                                    OutlinedButton(
                                                      style: OutlinedButton
                                                          .styleFrom(
                                                        visualDensity:
                                                            VisualDensity
                                                                .compact,
                                                      ),
                                                      onPressed: () =>
                                                          showHelpMeStartSheet(
                                                        context: context,
                                                        apiClient:
                                                            widget.apiClient,
                                                        userId: widget.user.id,
                                                        focusController:
                                                            _effectiveFocusController,
                                                        initialTaskTitle:
                                                            suggestion
                                                                .taskTitle,
                                                        initialShrink: true,
                                                        notificationsEnabled:
                                                            _hasNotificationChannel,
                                                        onEnableNotificationsRequested:
                                                            widget
                                                                .onEnableNotificationsRequested,
                                                      ),
                                                      child: const Text(
                                                          'صغّر الخطوة'),
                                                    ),
                                                    OutlinedButton.icon(
                                                      style: OutlinedButton
                                                          .styleFrom(
                                                        visualDensity:
                                                            VisualDensity
                                                                .compact,
                                                      ),
                                                      onPressed: () {
                                                        final existing =
                                                            _approvedBreakdownByMsgId[
                                                                msg.id];
                                                        _openChatBreakdownEditor(
                                                          msgId: msg.id,
                                                          taskTitle: suggestion
                                                              .taskTitle,
                                                          sourceType: existing !=
                                                                  null
                                                              ? 'daily_plan'
                                                              : suggestion
                                                                  .sourceType,
                                                          sourceId:
                                                              existing?.id ??
                                                                  suggestion
                                                                      .sourceId,
                                                          initialSteps:
                                                              existing?.steps ??
                                                                  const [],
                                                        );
                                                      },
                                                      icon: const Icon(
                                                        Icons
                                                            .splitscreen_rounded,
                                                        size: 15,
                                                      ),
                                                      label: const Text(
                                                        'قسّم المهمة',
                                                      ),
                                                    ),
                                                    TextButton(
                                                      style:
                                                          TextButton.styleFrom(
                                                        visualDensity:
                                                            VisualDensity
                                                                .compact,
                                                      ),
                                                      onPressed: () =>
                                                          showHelpMeStartSheet(
                                                        context: context,
                                                        apiClient:
                                                            widget.apiClient,
                                                        userId: widget.user.id,
                                                        focusController:
                                                            _effectiveFocusController,
                                                        notificationsEnabled:
                                                            _hasNotificationChannel,
                                                        onEnableNotificationsRequested:
                                                            widget
                                                                .onEnableNotificationsRequested,
                                                      ),
                                                      child: const Text(
                                                          'غيّر المهمة'),
                                                    ),
                                                  ],
                                                ),
                                                if (_approvedBreakdownByMsgId[
                                                        msg.id] !=
                                                    null)
                                                  TaskStepsChecklistWidget(
                                                    steps:
                                                        _approvedBreakdownByMsgId[
                                                                msg.id]!
                                                            .steps,
                                                    onToggleStep: (i, v) =>
                                                        _toggleChatBreakdownStep(
                                                      msg.id,
                                                      i,
                                                      v,
                                                    ),
                                                    onEditSteps: () {
                                                      final existing =
                                                          _approvedBreakdownByMsgId[
                                                              msg.id]!;
                                                      _openChatBreakdownEditor(
                                                        msgId: msg.id,
                                                        taskTitle: suggestion
                                                            .taskTitle,
                                                        sourceType:
                                                            'daily_plan',
                                                        sourceId: existing.id,
                                                        initialSteps:
                                                            existing.steps,
                                                      );
                                                    },
                                                  ),
                                              ],
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                  ],
                                  if (!isUser &&
                                      msg.planDraft != null &&
                                      !_dismissedCardMsgIds.contains(msg.id)) ...[
                                    _buildChatPlanDraftCard(msg),
                                  ],
                                  if (!isUser &&
                                      msg.recurrenceDraft != null &&
                                      !_dismissedCardMsgIds.contains(msg.id)) ...[
                                    _buildChatRecurrenceDraftCard(msg),
                                  ],
                                  if (!isUser &&
                                      msg.preferenceSuggestion != null &&
                                      !_dismissedCardMsgIds.contains(msg.id)) ...[
                                    _buildChatPreferenceCard(msg),
                                  ],
                                  if (!isUser &&
                                      msg.sendFailed &&
                                      msg.failedDraftText != null &&
                                      msg.failedDraftText!.isNotEmpty) ...[
                                    const SizedBox(height: 8),
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 6,
                                      children: [
                                        OutlinedButton.icon(
                                          style: OutlinedButton.styleFrom(
                                            visualDensity:
                                                VisualDensity.compact,
                                          ),
                                          onPressed: () {
                                            final draft = msg.failedDraftText!;
                                            final reqId = msg.clientRequestId;
                                            if (_controller.text.trim() ==
                                                draft.trim()) {
                                              _controller.clear();
                                            }
                                            setState(() {
                                              _messages.removeWhere(
                                                (m) =>
                                                    m.id == msg.id ||
                                                    (reqId != null &&
                                                        m.role == 'user' &&
                                                        m.clientRequestId ==
                                                            reqId &&
                                                        m.deliveryState ==
                                                            'failed'),
                                              );
                                            });
                                            _send(draft, null, reqId);
                                          },
                                          icon: const Icon(
                                            Icons.refresh_rounded,
                                            size: 16,
                                          ),
                                          label: const Text('إعادة المحاولة'),
                                        ),
                                        TextButton(
                                          style: TextButton.styleFrom(
                                            visualDensity:
                                                VisualDensity.compact,
                                          ),
                                          onPressed: () {
                                            _controller.text =
                                                msg.failedDraftText!;
                                            _controller.selection =
                                                TextSelection.collapsed(
                                              offset: _controller.text.length,
                                            );
                                            _composerFocusNode.requestFocus();
                                          },
                                          child: const Text('تعديل في المربع'),
                                        ),
                                      ],
                                    ),
                                  ],
                                  if (!isUser && msg.createdReminders.isNotEmpty) ...[
                                    ...msg.createdReminders
                                        .map(_buildChatReminderCard),
                                  ] else if (!isUser &&
                                      !msg.isIncognito &&
                                      _claimsReminderSaved(msg.content) &&
                                      !msg.content.contains('لم يتم حفظ أي تذكير')) ...[
                                    const SizedBox(height: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 6,
                                      ),
                                      decoration: BoxDecoration(
                                        color: AppTheme.amberGlow.withValues(alpha: 0.14),
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                          color: AppTheme.amberGlow.withValues(alpha: 0.45),
                                        ),
                                      ),
                                      child: const Text(
                                        '⚠️ لم يتم حفظ التذكير في قاعدة البيانات أثناء هذا الرد — أضفه من تبويب التذكيرات أو أعد الطلب بصيغة واضحة.',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: AppTheme.amberGlow,
                                        ),
                                      ),
                                    ),
                                  ],
                                  if (!isUser) ...[
                                    const SizedBox(height: 10),
                                    Divider(
                                      height: 1,
                                      color: p.borderSubtle,
                                    ),
                                    const SizedBox(height: 8),
                                    Align(
                                      alignment: AlignmentDirectional.centerStart,
                                      child: OutlinedButton.icon(
                                        onPressed: () =>
                                            _toggleSpeakMessage(msg),
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor:
                                              _speakingMsgId == msg.id
                                                  ? p.coral
                                                  : p.primary,
                                          side: BorderSide(
                                            color: (_speakingMsgId == msg.id
                                                    ? p.coral
                                                    : p.primary)
                                                .withValues(alpha: 0.32),
                                          ),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 12,
                                            vertical: 6,
                                          ),
                                          visualDensity: VisualDensity.compact,
                                          shape: RoundedRectangleBorder(
                                            borderRadius:
                                                BorderRadius.circular(999),
                                          ),
                                        ),
                                        icon: _loadingVoiceMsgId == msg.id
                                            ? SizedBox(
                                                width: 13,
                                                height: 13,
                                                child:
                                                    CircularProgressIndicator(
                                                  strokeWidth: 2,
                                                  color: p.primary,
                                                ),
                                              )
                                            : _speakingMsgId == msg.id
                                                ? VoiceWaveformBadge(
                                                    active: true,
                                                    color: p.coral,
                                                  )
                                                : const Icon(
                                                    Icons.volume_up_rounded,
                                                    size: 16,
                                                  ),
                                        label: Text(
                                          _loadingVoiceMsgId == msg.id
                                              ? 'جاري تحضير الصوت...'
                                              : _speakingMsgId == msg.id
                                                  ? 'إيقاف الصوت'
                                                  : 'استمع للرد (${_voiceGender == "male" ? "ولد" : "بنت"})',
                                          style: const TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            ),
                          ),
                        );
                      },
                    ),
        ),
        if (_sendQueue.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 2),
            child: Semantics(
              container: true,
              excludeSemantics: true,
              liveRegion: true,
              label:
                  'رسالتك في قائمة الانتظار، عدد الرسائل المنتظرة ${_sendQueue.length}',
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: p.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: p.primary.withValues(alpha: 0.3)),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.schedule_send_rounded,
                      size: 16,
                      color: p.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'رسالتك في قائمة الانتظار (${_sendQueue.length}) — ستُرسل فور انتهاء الرد الحالي',
                        style: TextStyle(fontSize: 12, color: p.textPrimary),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        if (_pendingImageBytes != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: p.surfaceElevated,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: p.primary.withValues(alpha: 0.3)),
              ),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.memory(
                      _pendingImageBytes!,
                      width: 52,
                      height: 52,
                      fit: BoxFit.cover,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _pendingImageName ?? 'صورة جاهزة للإرسال',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                            color: p.textPrimary,
                          ),
                        ),
                        Text(
                          '${(_pendingImageBytes!.lengthInBytes / 1024).toStringAsFixed(0)} KB — اضغط إرسال',
                          style: TextStyle(color: p.primary, fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'إزالة الصورة',
                    onPressed: () => setState(() {
                      _pendingImageBase64 = null;
                      _pendingImageMimeType = null;
                      _pendingImageName = null;
                      _pendingImageBytes = null;
                    }),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
          ),
        if (_recording)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: p.danger.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: p.danger.withValues(alpha: 0.45)),
              ),
              child: Row(
                children: [
                  Icon(Icons.graphic_eq_rounded, color: p.danger),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'جاري التسجيل... 00:${_recordingSeconds.toString().padLeft(2, '0')}',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: p.textPrimary,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: _cancelRecordingUi,
                    child: const Text('إلغاء'),
                  ),
                  FilledButton.icon(
                    onPressed: _finishAndSendVoice,
                    icon: const Icon(Icons.send_rounded, size: 16),
                    label: const Text('إرسال'),
                  ),
                ],
              ),
            ),
          ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              decoration: BoxDecoration(
                color: p.surfaceElevated,
                borderRadius: BorderRadius.circular(28),
                border: Border.all(color: p.borderSubtle),
                boxShadow: [
                  BoxShadow(
                    color: p.shadowColor,
                    blurRadius: 16,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Row(
                children: [
                  IconButton(
                    onPressed: _sending ? null : _pickImage,
                    tooltip: 'رفع صورة',
                    style: IconButton.styleFrom(
                      backgroundColor: p.teal.withValues(alpha: 0.12),
                    ),
                    icon: Icon(
                      Icons.add_photo_alternate_rounded,
                      color: p.teal,
                    ),
                  ),
                  const SizedBox(width: 4),
                  IconButton(
                    onPressed: _sending ? null : _toggleVoiceRecording,
                    tooltip: _recording ? 'إيقاف وإرسال الصوت' : 'تسجيل صوت',
                    style: IconButton.styleFrom(
                      backgroundColor: _recording
                          ? p.danger.withValues(alpha: 0.18)
                          : p.coral.withValues(alpha: 0.14),
                    ),
                    icon: Icon(
                      _recording ? Icons.stop_rounded : Icons.mic_rounded,
                      color: _recording ? p.danger : p.coral,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      focusNode: _composerFocusNode,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: const InputDecoration(
                        hintText: 'اكتب رسالتك أو طلب التذكير...',
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                        isDense: true,
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 10,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton.filled(
                    onPressed: () => _send(),
                    tooltip: _sending ? 'إضافة لقائمة الانتظار' : 'إرسال',
                    style: IconButton.styleFrom(
                      backgroundColor: p.primary,
                      foregroundColor: p.onPrimary,
                    ),
                    icon: _sending
                        ? const Icon(Icons.schedule_send_rounded)
                        : const Icon(Icons.send_rounded),
                  ),
                ],
              ),
            ),
          ),
        ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildChatPlanDraftCard(ChatMessageModel msg) {
    final p = AppTheme.of(context);
    final draft = msg.planDraft!;
    final items = _editablePlanDrafts.putIfAbsent(
      msg.id,
      () => List<DailyPlanItemModel>.from(draft.items),
    );
    final isSaved = _savedPlanDraftMsgIds.contains(msg.id);

    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: p.cardElevated,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: (isSaved ? p.teal : p.amberGlow).withValues(alpha: 0.45),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                isSaved ? Icons.check_circle_outline : Icons.edit_calendar_rounded,
                size: 18,
                color: isSaved ? p.teal : p.amberGlow,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  isSaved
                      ? 'تم اعتماد وحفظ خطة اليوم (${draft.planDate}) ✅'
                      : 'مسودة خطة اليوم — راجع وعدّل قبل الحفظ (${draft.planDate})',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 12.5,
                    color: isSaved ? p.teal : p.amberGlow,
                  ),
                ),
              ),
            ],
          ),
          if (draft.summaryNote.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              draft.summaryNote,
              style: TextStyle(fontSize: 11.5, color: p.textMuted),
            ),
          ],
          const SizedBox(height: 8),
          for (int i = 0; i < items.length; i++)
            Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: p.surfaceElevated,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: p.borderSubtle),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${items[i].category}: ${items[i].details}',
                          style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: p.textPrimary),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          items[i].remindEnabled && items[i].remindAtTime != null
                              ? '⏰ مهمة مجدولة (${items[i].remindAtTime})'
                              : '○ مهمة بلا موعد',
                          style: TextStyle(
                            fontSize: 11,
                            color: items[i].remindEnabled
                                ? p.teal
                                : p.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (!isSaved) ...[
                    IconButton(
                      tooltip: 'تعديل المهمة',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.edit_outlined, size: 16),
                      onPressed: () async {
                        final detCtrl =
                            TextEditingController(text: items[i].details);
                        bool remOn = items[i].remindEnabled;
                        String remTime = items[i].remindAtTime ?? '18:00';
                        final ok = await showDialog<bool>(
                          context: context,
                          builder: (ctx) => StatefulBuilder(
                            builder: (ctx, setD) => AlertDialog(
                              title: const Text('تعديل مهمة في المسودة'),
                              content: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  TextField(
                                    controller: detCtrl,
                                    decoration: const InputDecoration(
                                        labelText: 'تفاصيل المهمة'),
                                  ),
                                  const SizedBox(height: 8),
                                  SwitchListTile(
                                    contentPadding: EdgeInsets.zero,
                                    value: remOn,
                                    onChanged: (v) => setD(() => remOn = v),
                                    title: Text(
                                      remOn
                                          ? 'تذكير في $remTime 🔔'
                                          : 'مهمة بلا موعد',
                                      style: const TextStyle(fontSize: 13),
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
                                  child: const Text('تعديل'),
                                ),
                              ],
                            ),
                          ),
                        );
                        if (ok == true && detCtrl.text.trim().isNotEmpty) {
                          setState(() {
                            items[i] = DailyPlanItemModel(
                              id: items[i].id,
                              planDate: items[i].planDate,
                              category: items[i].category,
                              details: detCtrl.text.trim(),
                              remindAtTime: remOn ? remTime : null,
                              remindEnabled: remOn,
                              isDone: items[i].isDone,
                              position: i,
                            );
                          });
                        }
                      },
                    ),
                    if (i > 0)
                      IconButton(
                        tooltip: 'تحريك لأعلى',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.arrow_upward_rounded, size: 16),
                        onPressed: () {
                          setState(() {
                            final moved = items.removeAt(i);
                            items.insert(i - 1, moved);
                          });
                        },
                      ),
                    if (i < items.length - 1)
                      IconButton(
                        tooltip: 'تحريك لأسفل',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.arrow_downward_rounded, size: 16),
                        onPressed: () {
                          setState(() {
                            final moved = items.removeAt(i);
                            items.insert(i + 1, moved);
                          });
                        },
                      ),
                    IconButton(
                      tooltip: 'حذف من المسودة',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.delete_outline,
                          size: 16, color: AppTheme.danger),
                      onPressed: () {
                        setState(() => items.removeAt(i));
                      },
                    ),
                  ],
                ],
              ),
            ),
          if (!isSaved) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                      visualDensity: VisualDensity.compact),
                  onPressed: items.isEmpty
                      ? null
                      : () async {
                          final messenger = ScaffoldMessenger.of(context);
                          try {
                            await widget.apiClient.saveDailyPlan(
                              userId: widget.user.id,
                              planDate: draft.planDate,
                              items: items,
                              timezoneOffsetMinutes:
                                  DateTime.now().timeZoneOffset.inMinutes,
                            );
                            widget.onRemindersOrMemoriesUpdated();
                            if (mounted) {
                              setState(() => _savedPlanDraftMsgIds.add(msg.id));
                              messenger.showSnackBar(
                                const SnackBar(
                                  content: Text('تم حفظ خطة اليوم في تبويب «يومي» ✅'),
                                ),
                              );
                            }
                          } catch (e) {
                            if (mounted) {
                              messenger.showSnackBar(
                                SnackBar(content: Text(friendlyUiError(e, fallback: 'تعذر حفظ الخطة.'))),
                              );
                            }
                          }
                        },
                  icon: const Icon(Icons.save_rounded, size: 16),
                  label: const Text('اعتماد وحفظ الخطة'),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact),
                  onPressed: () =>
                      setState(() => _dismissedCardMsgIds.add(msg.id)),
                  child: const Text('تجاهل'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildChatRecurrenceDraftCard(ChatMessageModel msg) {
    final p = AppTheme.of(context);
    final draft = msg.recurrenceDraft!;
    final isSaved = _savedRecurrenceMsgIds.contains(msg.id);

    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: p.cardElevated,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.primary.withValues(alpha: 0.38)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            isSaved
                ? 'تم حفظ التذكير المتكرر ✅'
                : 'مراجعة قاعدة التكرار قبل الحفظ',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 12.5,
              color: p.primary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'المهمة: ${draft.title}',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: p.textPrimary,
            ),
          ),
          Text(
            'القاعدة: ${draft.recurrenceDescription}',
            style: TextStyle(fontSize: 12, color: p.textPrimary),
          ),
          if (draft.limitationNote != null) ...[
            const SizedBox(height: 4),
            Text(
              draft.limitationNote!,
              style: TextStyle(fontSize: 11, color: p.amberGlow),
            ),
          ],
          if (!isSaved) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                      visualDensity: VisualDensity.compact),
                  onPressed: () async {
                    final messenger = ScaffoldMessenger.of(context);
                    try {
                      final rule = draft.rule;
                      final daysList = ((rule['days'] as List<dynamic>?) ?? const [])
                          .map((e) => e.toString())
                          .toList();
                      await widget.apiClient.createRecurringReminder(
                        userId: widget.user.id,
                        title: draft.title,
                        freq: (rule['freq'] as String?) ?? 'daily',
                        days: daysList.isEmpty ? null : daysList,
                        timeHhmm: (rule['time_hhmm'] as String?) ?? '09:00',
                        notes: draft.notes,
                        timezoneOffsetMinutes:
                            DateTime.now().timeZoneOffset.inMinutes,
                      );
                      widget.onRemindersOrMemoriesUpdated();
                      if (mounted) {
                        setState(() => _savedRecurrenceMsgIds.add(msg.id));
                        messenger.showSnackBar(
                          SnackBar(
                            content: Text('تم حفظ «${draft.title}» (${draft.recurrenceDescription}) ✅'),
                          ),
                        );
                      }
                    } catch (e) {
                      if (mounted) {
                        messenger.showSnackBar(
                          SnackBar(content: Text(friendlyUiError(e, fallback: 'تعذر تأكيد التكرار.'))),
                        );
                      }
                    }
                  },
                  icon: const Icon(Icons.repeat_rounded, size: 16),
                  label: const Text('تأكيد وحفظ التكرار'),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact),
                  onPressed: () =>
                      setState(() => _dismissedCardMsgIds.add(msg.id)),
                  child: const Text('إلغاء'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildChatPreferenceCard(ChatMessageModel msg) {
    final p = AppTheme.of(context);
    final pref = msg.preferenceSuggestion!;
    final isSaved = _savedPrefMsgIds.contains(msg.id);

    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: p.cardElevated,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.coral.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            isSaved ? 'تم حفظ التفضيل ✅' : pref.questionAr,
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 12.5,
              color: p.textPrimary,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            pref.displayLabelAr,
            style: TextStyle(fontSize: 12, color: p.primary),
          ),
          if (!isSaved) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                FilledButton(
                  style: FilledButton.styleFrom(
                      visualDensity: VisualDensity.compact),
                  onPressed: () async {
                    final messenger = ScaffoldMessenger.of(context);
                    try {
                      UserProfile updated;
                      final k = pref.preferenceKey;
                      final v = pref.preferenceValue.trim();
                      if (k == 'response_length_pref') {
                        updated = await widget.apiClient.updateUserPreferences(
                          widget.user.id,
                          responseLengthPref: v,
                        );
                      } else if (k == 'user_gender') {
                        updated = await widget.apiClient.updateUserPreferences(
                          widget.user.id,
                          userGender: v,
                        );
                      } else if (k == 'allow_nicknames') {
                        updated = await widget.apiClient.updateUserPreferences(
                          widget.user.id,
                          allowNicknames: v.toLowerCase() == 'true',
                        );
                      } else if (k == 'preferred_focus_windows') {
                        updated = await widget.apiClient.updateUserPreferences(
                          widget.user.id,
                          preferredFocusWindows: v,
                        );
                      } else if (k == 'proactive_followup_enabled') {
                        updated = await widget.apiClient.updateUserPreferences(
                          widget.user.id,
                          proactiveFollowupEnabled: v.toLowerCase() == 'true',
                        );
                      } else if (k == 'quiet_hours' && v.contains('-')) {
                        final parts = v.split('-');
                        updated = await widget.apiClient.updateUserPreferences(
                          widget.user.id,
                          quietHoursStart: parts[0].trim(),
                          quietHoursEnd: parts[1].trim(),
                        );
                      } else if (k == 'work_days') {
                        updated = await widget.apiClient.updateUserPreferences(
                          widget.user.id,
                          workDays: v
                              .split(',')
                              .map((e) => e.trim())
                              .where((e) => e.isNotEmpty)
                              .toList(),
                        );
                      } else {
                        updated = await widget.apiClient.updateUserPreferences(
                          widget.user.id,
                          followupDailyLimit: int.tryParse(v) ?? 2,
                        );
                      }
                      widget.onUserUpdated?.call(updated);
                      if (mounted) {
                        setState(() => _savedPrefMsgIds.add(msg.id));
                        messenger.showSnackBar(
                          const SnackBar(content: Text('تم حفظ التفضيل ✅')),
                        );
                      }
                    } catch (e) {
                      if (mounted) {
                        messenger.showSnackBar(
                          SnackBar(content: Text(friendlyUiError(e, fallback: 'تعذر حفظ التفضيل.'))),
                        );
                      }
                    }
                  },
                  child: const Text('احفظ التفضيل'),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact),
                  onPressed: () =>
                      setState(() => _dismissedCardMsgIds.add(msg.id)),
                  child: const Text('تجاهل'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _TypingIndicatorBubble extends StatefulWidget {
  final bool takingLong;
  final String tipText;
  final double maxWidth;
  final VoidCallback? onCancel;

  const _TypingIndicatorBubble({
    required this.takingLong,
    required this.tipText,
    required this.maxWidth,
    this.onCancel,
  });

  @override
  State<_TypingIndicatorBubble> createState() => _TypingIndicatorBubbleState();
}

class _TypingIndicatorBubbleState extends State<_TypingIndicatorBubble>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduceMotion) {
      if (_anim.isAnimating) _anim.stop();
      _anim.value = 0.0;
    } else if (!_anim.isAnimating) {
      _anim.repeat();
    }
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = AppTheme.of(context);
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return Semantics(
      liveRegion: true,
      label: widget.takingLong
          ? 'المساعد يجهّز الرد وقد يستغرق وقتاً أطول'
          : 'المساعد يكتبلك الآن',
      child: Align(
      alignment: AlignmentDirectional.centerStart,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 5),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        constraints: BoxConstraints(maxWidth: widget.maxWidth),
        decoration: BoxDecoration(
          color: p.aiBubbleBg,
          borderRadius: const BorderRadiusDirectional.only(
            topStart: Radius.circular(20),
            topEnd: Radius.circular(20),
            bottomEnd: Radius.circular(20),
            bottomStart: Radius.circular(6),
          ),
          border: Border.all(
            color: p.primary.withValues(alpha: 0.28),
          ),
          boxShadow: [
            BoxShadow(
              color: p.shadowColor,
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                AnimatedBuilder(
                  animation: _anim,
                  builder: (context, _) {
                    return Row(
                      mainAxisSize: MainAxisSize.min,
                      children: List.generate(3, (i) {
                        final phase = (_anim.value - i * 0.2) % 1.0;
                        final bounce =
                            phase < 0.5 ? (1.0 - (phase - 0.25).abs() * 4) : 0.0;
                        final offset = bounce.clamp(0.0, 1.0) * -5.0;
                        return Transform.translate(
                          offset: Offset(0, offset),
                          child: Container(
                            margin: const EdgeInsets.symmetric(horizontal: 3),
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: i == 0
                                  ? p.primary
                                  : (i == 1 ? p.violet : p.coral),
                              shape: BoxShape.circle,
                            ),
                          ),
                        );
                      }),
                    );
                  },
                ),
                Text(
                  'بيكتبلك...',
                  style: TextStyle(
                    color: p.textMuted,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  '• يجهّز الرد',
                  style: TextStyle(color: p.primary, fontSize: 11.5),
                ),
                if (widget.onCancel != null)
                  TextButton(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      foregroundColor: p.textMuted,
                    ),
                    onPressed: widget.onCancel,
                    child: const Text('إلغاء الطلب', style: TextStyle(fontSize: 11.5)),
                  ),
              ],
            ),
            if (widget.takingLong) ...[
              const SizedBox(height: 8),
              Text(
                'قد يستغرق الرد وقتاً أطول قليلاً ⏳ — حالة الطلب:',
                style: TextStyle(
                  color: p.coral,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              AnimatedSwitcher(
                duration: reduceMotion
                    ? Duration.zero
                    : const Duration(milliseconds: 220),
                child: Text(
                  widget.tipText,
                  key: ValueKey(widget.tipText),
                  style: TextStyle(
                    color: p.textPrimary,
                    fontSize: 13,
                    height: 1.4,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    ),
    );
  }
}

class _FormattedChatText extends StatelessWidget {
  final String content;
  final Color? textColor;

  const _FormattedChatText({required this.content, this.textColor});

  static final RegExp _headingRe = RegExp(r'^\s{0,3}#{1,6}\s+');
  static final RegExp _bulletRe = RegExp(r'^\s*[-*]\s+');
  static final RegExp _boldRe = RegExp(r'\*\*(.+?)\*\*', dotAll: true);

  static String _normalizeMarkdownLines(String raw) {
    final lines = raw.split('\n');
    final out = <String>[];
    for (final line in lines) {
      var trimmed = line.replaceFirst(_headingRe, '');
      trimmed = trimmed.replaceFirst(_bulletRe, '• ');
      out.add(trimmed);
    }
    return out.join('\n');
  }

  static List<TextSpan> _parseBoldSpans(
    String text,
    TextStyle baseStyle,
    Color resolvedColor,
  ) {
    final spans = <TextSpan>[];
    int lastEnd = 0;
    for (final match in _boldRe.allMatches(text)) {
      if (match.start > lastEnd) {
        spans.add(TextSpan(text: text.substring(lastEnd, match.start)));
      }
      final boldText = match.group(1) ?? '';
      spans.add(
        TextSpan(
          text: boldText,
          style: baseStyle.copyWith(
            fontWeight: FontWeight.w800,
            color: resolvedColor,
          ),
        ),
      );
      lastEnd = match.end;
    }
    if (lastEnd < text.length) {
      spans.add(TextSpan(text: text.substring(lastEnd)));
    }
    if (spans.isEmpty) {
      spans.add(TextSpan(text: text));
    }
    return spans;
  }

  @override
  Widget build(BuildContext context) {
    final p = AppTheme.of(context);
    final resolvedColor = textColor ?? p.textPrimary;
    final baseStyle = DefaultTextStyle.of(context).style.copyWith(
          height: 1.48,
          color: resolvedColor,
        );
    final normalized = _normalizeMarkdownLines(content);
    return RichText(
      text: TextSpan(
        style: baseStyle,
        children: _parseBoldSpans(normalized, baseStyle, resolvedColor),
      ),
    );
  }
}

class _UserDeliveryStatusBadge extends StatelessWidget {
  final String state; // 'sending' | 'sent' | 'failed' | 'queued'
  final Color textColor;

  const _UserDeliveryStatusBadge({
    required this.state,
    required this.textColor,
  });

  @override
  Widget build(BuildContext context) {
    final bool isFailed = state == 'failed';
    final String label;
    final IconData icon;
    final Color fg;
    switch (state) {
      case 'sending':
        label = 'جارٍ الإرسال…';
        icon = Icons.schedule_rounded;
        fg = textColor.withValues(alpha: 0.88);
        break;
      case 'failed':
        label = 'فشل الإرسال';
        icon = Icons.error_outline_rounded;
        fg = const Color(0xFFFCA5A5);
        break;
      case 'queued':
        label = 'في قائمة الانتظار';
        icon = Icons.hourglass_bottom_rounded;
        fg = textColor.withValues(alpha: 0.88);
        break;
      default:
        label = 'تم الإرسال';
        icon = Icons.done_all_rounded;
        fg = textColor.withValues(alpha: 0.86);
    }
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 12, color: fg),
        const SizedBox(width: 4),
        Text(
          label,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: isFailed ? FontWeight.w700 : FontWeight.w600,
            color: fg,
          ),
        ),
      ],
    );
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: 'حالة الرسالة: $label',
      child: isFailed
          ? Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: const Color(0xFF3B1219),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: const Color(0xFFFCA5A5).withValues(alpha: 0.45),
                ),
              ),
              child: content,
            )
          : content,
    );
  }
}

class _QuickChip extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  const _QuickChip({required this.label, required this.onTap});

  static final RegExp _emojiStripRe = RegExp(
    r'[\u{1F300}-\u{1FAFF}\u{2600}-\u{27BF}]',
    unicode: true,
  );

  @override
  Widget build(BuildContext context) {
    final p = AppTheme.of(context);
    final semanticName = label.replaceAll(_emojiStripRe, '').trim();
    return OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        foregroundColor: p.textPrimary,
        backgroundColor: p.surfaceElevated,
        side: BorderSide(color: p.borderSubtle),
        shape: const StadiumBorder(),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        minimumSize: const Size(0, 36),
        visualDensity: VisualDensity.compact,
      ),
      child: Text(
        label,
        semanticsLabel: semanticName.isNotEmpty ? semanticName : label,
        softWrap: false,
        overflow: TextOverflow.visible,
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _CustomMinutesDialog extends StatefulWidget {
  final int initialMinutes;

  const _CustomMinutesDialog({required this.initialMinutes});

  @override
  State<_CustomMinutesDialog> createState() => _CustomMinutesDialogState();
}

class _CustomMinutesDialogState extends State<_CustomMinutesDialog> {
  late final TextEditingController _ctrl;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialMinutes.toString());
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _submit() {
    final parsed = int.tryParse(_ctrl.text.trim());
    if (parsed == null || parsed < 2 || parsed > 90) {
      setState(() => _errorText = 'أدخل عدد دقائق بين 2 و90');
      return;
    }
    Navigator.pop(context, parsed);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('مدة جلسة مخصصة'),
      content: TextField(
        controller: _ctrl,
        keyboardType: TextInputType.number,
        autofocus: true,
        decoration: InputDecoration(
          labelText: 'عدد الدقائق (من 2 إلى 90)',
          hintText: 'مثال: 15',
          errorText: _errorText,
        ),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('تطبيق'),
        ),
      ],
    );
  }
}

final RegExp _coherentListStepLineRe = RegExp(
  r'^(?:[٠-٩\d]+[\.\)\-:]\s+|[-•*]\s+|(?:أولاً|اولاً|ثانياً|تانياً|ثالثاً|الخطوة\s+(?:الأولى|الاولى|التانية|الثانية|الأولانية))(?:\s*:|\s+))',
);
final RegExp _coherentIntroPairRe = RegExp(
  r'(?:خطوتين|حاجتين|نقطتين|أهم\s*[٢2]|two\s+steps)',
  caseSensitive: false,
);
final RegExp _coherentDanglingColonRe = RegExp(r'[:：؛]\s*$');

/// Returns true only when hiding part of [raw] preserves a complete preview
/// and still leaves substantial trailing detail behind the expand toggle.
bool shouldCollapseAssistantReply(String raw) {
  final text = raw.trim();
  final nonEmptyLines =
      text.split('\n').where((l) => l.trim().isNotEmpty).toList();
  if (text.length <= 220 && nonEmptyLines.length <= 2) {
    return false;
  }
  final preview = buildCoherentReplyPreview(text);
  final basePreview = preview.endsWith('...')
      ? preview.substring(0, preview.length - 3)
      : preview;
  return text.length > basePreview.length + 75;
}

/// Builds a self-contained reply preview so multi-step intros never drop step 2.
String buildCoherentReplyPreview(String raw) {
  final lines = raw
      .trim()
      .split('\n')
      .map((l) => l.trimRight())
      .where((l) => l.trim().isNotEmpty)
      .toList();
  if (lines.isEmpty) return '';

  final chosen = <String>[];
  var listItemsIncluded = 0;
  int? pairIntroIndex;
  var charCount = 0;

  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    chosen.add(line);
    charCount += (chosen.length > 1 ? 1 : 0) + line.length;
    if (_coherentListStepLineRe.hasMatch(line.trim())) {
      listItemsIncluded++;
    }
    if (pairIntroIndex == null &&
        _coherentIntroPairRe.hasMatch(line) &&
        (_coherentDanglingColonRe.hasMatch(line.trim()) ||
            line.trim().length < 70)) {
      pairIntroIndex = i;
    }

    final hasNext = i + 1 < lines.length;
    if (!hasNext) break;

    final nextIsListItem = _coherentListStepLineRe.hasMatch(lines[i + 1].trim());
    final danglingColon = _coherentDanglingColonRe.hasMatch(line.trim());
    final needsPairAfterIntro =
        pairIntroIndex != null && (i - pairIntroIndex) < 2;
    final needsSecondListItem =
        nextIsListItem && listItemsIncluded == 1;

    if ((danglingColon || needsPairAfterIntro || needsSecondListItem) &&
        charCount < 360) {
      continue;
    }
    if (chosen.length < 2 && charCount < 220) {
      continue;
    }
    break;
  }

  var preview = chosen.join('\n');
  if (chosen.length == 1 && preview.length > 240) {
    var cut = preview.substring(0, 240);
    final sentenceEnd = cut.lastIndexOf(RegExp(r'[.!?؟]'));
    if (sentenceEnd > 110) {
      preview = cut.substring(0, sentenceEnd + 1);
    } else {
      final lastSpace = cut.lastIndexOf(' ');
      if (lastSpace > 90) cut = cut.substring(0, lastSpace);
      preview = '$cut...';
    }
  }
  // Avoid leaving an unclosed bold marker in preview.
  if ('**'.allMatches(preview).length.isOdd) {
    final lastBold = preview.lastIndexOf('**');
    if (lastBold >= 0) {
      preview = preview.replaceRange(lastBold, lastBold + 2, '');
    }
  }
  return preview;
}

class _ChatTopicsSidebarPanel extends StatelessWidget {
  final List<ChatThreadModel> threads;
  final String? activeThreadId;
  final bool creatingThread;
  final VoidCallback onNewChat;
  final void Function(String threadId) onSelectThread;
  final void Function(ChatThreadModel thread) onRenameThread;
  final void Function(ChatThreadModel thread) onDeleteThread;

  const _ChatTopicsSidebarPanel({
    required this.threads,
    required this.activeThreadId,
    required this.creatingThread,
    required this.onNewChat,
    required this.onSelectThread,
    required this.onRenameThread,
    required this.onDeleteThread,
  });

  String _relativeArabicTime(String iso) {
    final dt = DateTime.tryParse(iso)?.toLocal();
    if (dt == null) return '';
    final diff = DateTime.now().difference(dt);
    if (diff.inSeconds < 60) return 'الآن';
    if (diff.inMinutes < 60) return '${diff.inMinutes} د';
    if (diff.inHours < 24) return '${diff.inHours} س';
    if (diff.inDays < 30) return '${diff.inDays} ي';
    return '${dt.day}/${dt.month}';
  }

  @override
  Widget build(BuildContext context) {
    final p = AppTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
          child: OutlinedButton.icon(
            onPressed: creatingThread ? null : onNewChat,
            style: OutlinedButton.styleFrom(
              foregroundColor: p.textPrimary,
              backgroundColor: p.cardSurface,
              side: BorderSide(color: p.borderSubtle),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              alignment: AlignmentDirectional.centerStart,
            ),
            icon: creatingThread
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(Icons.add_rounded, size: 18, color: p.primary),
            label: const Text(
              'محادثة جديدة',
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 6),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'المواضيع والمحادثات',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: p.textMuted,
                  ),
                ),
              ),
              if (threads.isNotEmpty) ...[
                const SizedBox(width: 6),
                Text(
                  '${threads.length}',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: p.textMuted,
                  ),
                ),
              ],
            ],
          ),
        ),
        Divider(height: 1, color: p.borderSubtle),
        Expanded(
          child: threads.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Text(
                      'ابدأ محادثة وسننظّم كل موضوع في شات مستقل تلقائياً ✨',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: p.textMuted,
                        height: 1.5,
                      ),
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                  itemCount: threads.length,
                  itemBuilder: (ctx, i) {
                    final t = threads[i];
                    final isActive = t.id == activeThreadId;
                    final rel = _relativeArabicTime(t.updatedAt);
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Material(
                        color: isActive
                            ? p.primary.withValues(alpha: 0.14)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(10),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => onSelectThread(t.id),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(10),
                              border: isActive
                                  ? Border.all(
                                      color: p.primary.withValues(alpha: 0.45),
                                    )
                                  : null,
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        t.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: isActive
                                              ? FontWeight.w800
                                              : FontWeight.w600,
                                          color: isActive
                                              ? p.textPrimary
                                              : p.textMuted,
                                        ),
                                      ),
                                      if (t.lastMessagePreview.isNotEmpty) ...[
                                        const SizedBox(height: 2),
                                        Text(
                                          t.lastMessagePreview,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: p.textMuted,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                if (rel.isNotEmpty) ...[
                                  const SizedBox(width: 6),
                                  Text(
                                    rel,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: p.textMuted,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                                PopupMenuButton<String>(
                                  tooltip: 'خيارات المحادثة',
                                  padding: EdgeInsets.zero,
                                  icon: Icon(
                                    Icons.more_horiz_rounded,
                                    size: 16,
                                    color: p.textMuted,
                                  ),
                                  onSelected: (val) {
                                    if (val == 'rename') {
                                      onRenameThread(t);
                                    } else if (val == 'delete') {
                                      onDeleteThread(t);
                                    }
                                  },
                                  itemBuilder: (_) => const [
                                    PopupMenuItem(
                                      value: 'rename',
                                      child: Text('تعديل الاسم'),
                                    ),
                                    PopupMenuItem(
                                      value: 'delete',
                                      child: Text('حذف'),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _RenameThreadDialog extends StatefulWidget {
  final String initialTitle;

  const _RenameThreadDialog({required this.initialTitle});

  @override
  State<_RenameThreadDialog> createState() => _RenameThreadDialogState();
}

class _RenameThreadDialogState extends State<_RenameThreadDialog> {
  late final TextEditingController _ctrl =
      TextEditingController(text: widget.initialTitle);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('تغيير اسم المحادثة'),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        maxLength: 70,
        decoration: const InputDecoration(
          labelText: 'عنوان الموضوع',
          hintText: 'مثال: خطة المذاكرة، تمرين الجيم...',
        ),
        onSubmitted: (v) => Navigator.of(context).pop(v.trim()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_ctrl.text.trim()),
          child: const Text('حفظ'),
        ),
      ],
    );
  }
}
