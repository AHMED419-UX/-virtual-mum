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

const List<String> _kWaitingTipsAndFacts = [
  '💧 نصيحة: قوم اشرب كوباية مية دلوقتي — مخك 75% منه مية مش قهوة!',
  '🍎 نصيحة: لو مكلتش وجبة مفيدة النهارده، جسمك بيدور عليك في سجل المفقودين!',
  '🐙 معلومة مضحكة: الأخطبوط عنده 3 قلوب، ومع ذلك لسه أهدى مننا وقت المذاكرة.',
  '👀 نصيحة سريعة: افرد ضهرك وابعد عن الشاشة 20 ثانية — الرقبة ملهاش قطع غيار!',
  '🍌 معلومة إثرائية: الموز علميًا يُعتبر "توت" (Berry)، بينما الفراولة لأ!',
  '🍯 معلومة إثرائية: العسل الطبيعي عمره ما بيفسد؛ وُجد عسل صالح من آلاف السنين في مقابر الفراعنة!',
  '😴 نصيحة: قيلولة 20 دقيقة بترفع تركيزك أحسن من فنجان قهوة زيادة.',
  '🦩 معلومة مضحكة: طائر الفلامنجو بيتولد لونه رمادي، وبياخد لونه الوردي من الأكل اللي بياكله!',
];

class ChatScreen extends StatefulWidget {
  final VirtualMumApiClient apiClient;
  final UserProfile user;
  final void Function(UserProfile updated)? onUserUpdated;
  final VoidCallback onRemindersOrMemoriesUpdated;
  final bool notificationsEnabled;
  final Future<bool> Function()? onEnableNotificationsRequested;
  final ValueNotifier<int>? clearSignal;

  const ChatScreen({
    super.key,
    required this.apiClient,
    required this.user,
    this.onUserUpdated,
    required this.onRemindersOrMemoriesUpdated,
    this.notificationsEnabled = false,
    this.onEnableNotificationsRequested,
    this.clearSignal,
  });

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _controller = TextEditingController();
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
  final Map<String, ReminderModel> _editedRemindersById = {};
  final Set<String> _cancelledReminderIds = {};
  bool _micExplainedOnce = false;
  bool _pushGrantedLocal = false;
  CrisisSupportCard? _activeCrisisCard;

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
        final ready = st['subscribed'] == true || st['permission'] == 'granted';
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
    _stopWaitingTimers();
    _recordingTimer?.cancel();
    cancelVoiceRecording();
    stopSpeaking();
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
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

  Future<void> _loadHistory() async {
    try {
      final msgs = await widget.apiClient.getMessages(widget.user.id);
      if (mounted) {
        setState(() {
          _messages
            ..clear()
            ..addAll(msgs);
          _loadingHistory = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingHistory = false);
    }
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
          SnackBar(content: Text('تعذر تغيير النمط: $e')),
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
      await widget.apiClient.clearMessages(widget.user.id);
      if (mounted) {
        setState(() {
          _messages.clear();
          _activeCrisisCard = null;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم حذف المحادثة بنجاح.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذر حذف المحادثة: $e')),
        );
      }
    }
  }

  Future<void> _openCustomizerSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppTheme.midnight,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        String selectedRole = widget.user.baselineRole;
        String selectedVoice = _voiceGender;
        bool selectedIncognito = _incognito;

        return StatefulBuilder(
          builder: (ctx, setSheetState) {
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
                        const Icon(Icons.tune_rounded, color: AppTheme.teal),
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
                          selectedColor: AppTheme.amberGlow.withValues(alpha: 0.28),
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
                      subtitle: const Text(
                        'عند تفعيله لن تُحفظ الرسائل الجديدة في سجل المحادثة أو «معلوماتي».',
                        style: TextStyle(fontSize: 11.5, color: AppTheme.mutedText),
                      ),
                    ),
                    const Divider(color: Colors.white12, height: 22),
                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        _clearConversation();
                      },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppTheme.danger,
                        side: BorderSide(
                          color: AppTheme.danger.withValues(alpha: 0.45),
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
          SnackBar(content: Text('تعذر اختيار الصورة: $e')),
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
        setState(() => _speakingMsgId = msg.id);
        return;
      }
    }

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
      // Seamlessly fall back to browser Web Speech with matching gender tuning
    }

    if (!mounted || _loadingVoiceMsgId != msg.id) return;
    final lang = widget.user.locale.startsWith('ar') ? 'ar-EG' : 'en-US';
    final res = speakText(
      msg.content,
      preferredLang: lang,
      voiceGender: _voiceGender,
      onEnded: () {
        if (mounted && _speakingMsgId == msg.id) {
          setState(() => _speakingMsgId = null);
        }
      },
    );
    setState(() {
      _loadingVoiceMsgId = null;
      _speakingMsgId = res == 'OK' ? msg.id : null;
    });
    if (res != 'OK' && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تعذر النطق الصوتي: $res')),
      );
    }
  }

  Future<void> _send([String? quickPrompt, RecordedAudio? voiceAudio]) async {
    final text = (quickPrompt ?? _controller.text).trim();
    if (text.isEmpty && _pendingImageBase64 == null && voiceAudio == null) return;
    if (_sending) return;

    final imageB64 = _pendingImageBase64;
    final imageMime = _pendingImageMimeType ?? 'image/jpeg';
    final imageBytes = _pendingImageBytes;
    if (quickPrompt == null && voiceAudio == null) _controller.clear();

    setState(() {
      _sending = true;
      _pendingImageBase64 = null;
      _pendingImageMimeType = null;
      _pendingImageName = null;
      _pendingImageBytes = null;
      _messages.add(
        ChatMessageModel(
          id: 'local-${DateTime.now().millisecondsSinceEpoch}',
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
        ),
      );
    });
    _startWaitingTimers();
    _scrollToBottom();

    try {
      ChatTurnResult? res;
      final canStream = imageB64 == null && voiceAudio == null;
      String? streamMsgId;

      if (canStream) {
        final buf = StringBuffer();
        try {
          await for (final ev in widget.apiClient.streamChat(
            userId: widget.user.id,
            message: text,
            isIncognito: _incognito,
            notificationsReady: _hasNotificationChannel,
          )) {
            if (!mounted) return;
            if (ev.type == 'delta' && (ev.textChunk ?? '').isNotEmpty) {
              buf.write(ev.textChunk);
              if (streamMsgId == null) {
                _stopWaitingTimers();
                streamMsgId = 'stream-${DateTime.now().millisecondsSinceEpoch}';
                setState(() {
                  _takingLong = false;
                  _messages.add(
                    ChatMessageModel(
                      id: streamMsgId!,
                      role: 'assistant',
                      content: buf.toString(),
                      isIncognito: _incognito,
                      createdAt: DateTime.now().toIso8601String(),
                    ),
                  );
                });
              } else {
                setState(() {
                  final idx = _messages.indexWhere((m) => m.id == streamMsgId);
                  if (idx >= 0) {
                    _messages[idx] = ChatMessageModel(
                      id: streamMsgId!,
                      role: 'assistant',
                      content: buf.toString(),
                      isIncognito: _incognito,
                      createdAt: _messages[idx].createdAt,
                    );
                  }
                });
              }
              _scrollToBottom();
            } else if (ev.type == 'done' && ev.doneResult != null) {
              res = ev.doneResult;
            }
          }
        } catch (_) {
          // If stream fails before receiving text chunks, fall back transparently to /chat
          if (streamMsgId == null) {
            res = null;
          } else {
            rethrow;
          }
        }
      }

      res ??= await widget.apiClient.sendChat(
        userId: widget.user.id,
        message: text,
        isIncognito: _incognito,
        notificationsReady: _hasNotificationChannel,
        imageBase64: imageB64,
        imageMimeType: imageB64 != null ? imageMime : null,
        audioBase64: voiceAudio?.base64Data,
        audioMimeType: voiceAudio?.mimeType,
      );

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
        setState(() {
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
          );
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
        _scrollToBottom();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _messages.add(
            ChatMessageModel(
              id: 'err-${DateTime.now().millisecondsSinceEpoch}',
              role: 'assistant',
              content: 'حدث خطأ أثناء الاتصال بالذكاء الاصطناعي: $e',
              isIncognito: true,
              createdAt: DateTime.now().toIso8601String(),
            ),
          );
        });
      }
    } finally {
      _stopWaitingTimers();
      if (mounted) {
        setState(() {
          _sending = false;
          _takingLong = false;
        });
      }
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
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
          SnackBar(content: Text('تعذر تعديل التذكير: $e')),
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
          SnackBar(content: Text('تعذر إلغاء التذكير: $e')),
        );
      }
    }
  }

  Widget _buildChatReminderCard(ReminderModel rawRem) {
    final isCancelled = _cancelledReminderIds.contains(rawRem.id);
    final rem = _editedRemindersById[rawRem.id] ?? rawRem;

    if (isCancelled) {
      return Container(
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: AppTheme.midnight.withValues(alpha: 0.7),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
        ),
        child: Row(
          children: [
            const Icon(Icons.event_busy_rounded, size: 17, color: AppTheme.mutedText),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'تم إلغاء التذكير: ${rem.title}',
                style: const TextStyle(
                  fontSize: 12,
                  color: AppTheme.mutedText,
                  decoration: TextDecoration.lineThrough,
                ),
              ),
            ),
          ],
        ),
      );
    }

    final notifOk = _hasNotificationChannel;
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.midnight.withValues(alpha: 0.82),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.teal.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.alarm_on_rounded, color: AppTheme.teal, size: 18),
              const SizedBox(width: 6),
              const Expanded(
                child: Text(
                  'تأكيد التذكير',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.teal,
                  ),
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'أضف لتقويم Google',
                icon: const Icon(
                  Icons.event_available_rounded,
                  size: 18,
                  color: AppTheme.mutedText,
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
                const TextSpan(
                  text: 'المهمة: ',
                  style: TextStyle(color: AppTheme.mutedText, fontSize: 12.5),
                ),
                TextSpan(
                  text: rem.title,
                  style: const TextStyle(
                    color: AppTheme.cream,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          Text.rich(
            TextSpan(
              children: [
                const TextSpan(
                  text: 'الموعد: ',
                  style: TextStyle(color: AppTheme.mutedText, fontSize: 12.5),
                ),
                TextSpan(
                  text: formatReminderCardTime(rem.dueAt),
                  style: const TextStyle(
                    color: AppTheme.teal,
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
                color: notifOk ? AppTheme.teal : AppTheme.amberGlow,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'حالة التنبيه: ${notifOk ? "مفعّل" : "يحتاج إذن الإشعارات"}',
                  style: TextStyle(
                    fontSize: 12,
                    color: notifOk ? AppTheme.teal : AppTheme.amberGlow,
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
                  child: const Text(
                    'تفعيل الآن',
                    style: TextStyle(fontSize: 11.5, color: AppTheme.teal),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              OutlinedButton.icon(
                onPressed: () => _editChatReminder(rem),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppTheme.cream,
                  side: BorderSide(color: AppTheme.teal.withValues(alpha: 0.45)),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  visualDensity: VisualDensity.compact,
                ),
                icon: const Icon(Icons.edit_calendar_rounded, size: 15),
                label: const Text('تعديل الموعد', style: TextStyle(fontSize: 12)),
              ),
              TextButton.icon(
                onPressed: () => _cancelChatReminder(rem),
                style: TextButton.styleFrom(
                  foregroundColor: AppTheme.danger,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  visualDensity: VisualDensity.compact,
                ),
                icon: const Icon(Icons.cancel_outlined, size: 15),
                label: const Text('إلغاء', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final screenW = MediaQuery.sizeOf(context).width;
    final bubbleMaxWidth =
        screenW >= 860 ? 520.0 : (screenW * 0.80).clamp(240.0, 480.0);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppTheme.deepSpace.withValues(alpha: 0.56),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 780),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'أهلاً ${widget.user.displayName} 👋',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _incognito
                                ? 'الوضع المتخفي مفعّل (بدون حفظ)'
                                : _isRoasting
                                    ? 'وضع العصبي 🔥 شغّال'
                                    : 'اسألني أو قل لي "فكرني..."',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: _incognito || _isRoasting
                                  ? AppTheme.amberGlow
                                  : AppTheme.mutedText,
                              fontSize: 11.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: _openCustomizerSheet,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppTheme.cream,
                        side: BorderSide(
                          color: Colors.white.withValues(alpha: 0.18),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                      icon: const Icon(
                        Icons.tune_rounded,
                        size: 17,
                        color: AppTheme.teal,
                      ),
                      label: const Text(
                        'تخصيص المساعد',
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
        SizedBox(
          height: 38,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              _QuickChip(
                label: 'فكرني بكرة الساعة 8 أذاكر',
                onTap: () => _send('فكرني بكرة الساعة 8 أذاكر'),
              ),
              const SizedBox(width: 8),
              _QuickChip(
                label: 'رتب لي يومي',
                onTap: () => _send('أنا مضغوط النهارده، ساعدني أرتب يومي'),
              ),
              const SizedBox(width: 8),
              _QuickChip(
                label: 'شجعني على طريقتك 😂',
                onTap: () => _send('مكسل أذاكر ومش عايز أعمل حاجة، شجعني على طريقتك'),
              ),
              const SizedBox(width: 8),
              _QuickChip(
                label: 'بتتذكر عني إيه؟',
                onTap: () => _send('إيه الحاجات اللي فاكرها عني؟'),
              ),
            ],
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
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        color: AppTheme.cream,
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
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(
                          'ابدأ محادثتك الأولى مع Virtual Mum.\nيمكنك إرسال نص أو صورة أو طلب تذكير.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: AppTheme.mutedText),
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
                            ),
                          );
                        }
                        final msg = _messages[idx];
                        final isUser = msg.role == 'user';
                        final canCollapse = _isLongAssistantReply(msg);
                        final isExpanded = _expandedMsgIds.contains(msg.id);
                        final displayedText = (canCollapse && !isExpanded)
                            ? _buildShortPreview(msg.content)
                            : msg.content;
                        return RepaintBoundary(
                          child: Align(
                            alignment: isUser
                                ? AlignmentDirectional.centerEnd
                                : AlignmentDirectional.centerStart,
                            child: Container(
                              margin: const EdgeInsets.symmetric(vertical: 5),
                              padding: const EdgeInsets.all(14),
                              constraints: BoxConstraints(maxWidth: bubbleMaxWidth),
                              decoration: BoxDecoration(
                                color: isUser
                                    ? const Color(0xFF1D3846)
                                    : const Color(0xFF161A31),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: isUser
                                      ? AppTheme.teal.withValues(alpha: 0.36)
                                      : Colors.white.withValues(alpha: 0.10),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (msg.localImageBytes != null) ...[
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(10),
                                      child: Image.memory(
                                        msg.localImageBytes!,
                                        width: 220,
                                        fit: BoxFit.cover,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                  ] else if (msg.mediaType == 'image')
                                    const Padding(
                                      padding: EdgeInsets.only(bottom: 4),
                                      child: Text(
                                        '📷 صورة مرفقة',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: AppTheme.teal,
                                        ),
                                      ),
                                    ),
                                  _FormattedChatText(content: displayedText),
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
                                          foregroundColor: AppTheme.teal,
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
                                      color: Colors.white.withValues(alpha: 0.08),
                                    ),
                                    const SizedBox(height: 8),
                                    Align(
                                      alignment: AlignmentDirectional.centerStart,
                                      child: OutlinedButton.icon(
                                        onPressed: () => _toggleSpeakMessage(msg),
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor: _speakingMsgId == msg.id
                                              ? AppTheme.coral
                                              : AppTheme.teal,
                                          side: BorderSide(
                                            color: (_speakingMsgId == msg.id
                                                    ? AppTheme.coral
                                                    : AppTheme.teal)
                                                .withValues(alpha: 0.4),
                                          ),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 12,
                                            vertical: 6,
                                          ),
                                          visualDensity: VisualDensity.compact,
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(10),
                                          ),
                                        ),
                                        icon: _loadingVoiceMsgId == msg.id
                                            ? const SizedBox(
                                                width: 13,
                                                height: 13,
                                                child: CircularProgressIndicator(
                                                  strokeWidth: 2,
                                                  color: AppTheme.teal,
                                                ),
                                              )
                                            : _speakingMsgId == msg.id
                                                ? const VoiceWaveformBadge(
                                                    active: true,
                                                    color: AppTheme.coral,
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
                        );
                      },
                    ),
        ),
        if (_pendingImageBytes != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppTheme.cardSurface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppTheme.teal.withValues(alpha: 0.35)),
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
                          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                        ),
                        Text(
                          '${(_pendingImageBytes!.lengthInBytes / 1024).toStringAsFixed(0)} KB — اضغط إرسال',
                          style: const TextStyle(color: AppTheme.teal, fontSize: 11),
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
                color: AppTheme.danger.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppTheme.danger.withValues(alpha: 0.5)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.graphic_eq_rounded, color: AppTheme.danger),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'جاري التسجيل... 00:${_recordingSeconds.toString().padLeft(2, '0')}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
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
            child: Row(
              children: [
                IconButton.filledTonal(
                  onPressed: _sending ? null : _pickImage,
                  tooltip: 'رفع صورة',
                  style: IconButton.styleFrom(
                    backgroundColor: AppTheme.teal.withValues(alpha: 0.18),
                  ),
                  icon: const Icon(Icons.add_photo_alternate_rounded, color: AppTheme.teal),
                ),
                const SizedBox(width: 4),
                IconButton.filledTonal(
                  onPressed: _sending ? null : _toggleVoiceRecording,
                  tooltip: _recording ? 'إيقاف وإرسال الصوت' : 'تسجيل صوت',
                  style: IconButton.styleFrom(
                    backgroundColor: _recording
                        ? AppTheme.danger.withValues(alpha: 0.25)
                        : AppTheme.coral.withValues(alpha: 0.18),
                  ),
                  icon: Icon(
                    _recording ? Icons.stop_rounded : Icons.mic_rounded,
                    color: _recording ? AppTheme.danger : AppTheme.coral,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: TextField(
                    controller: _controller,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _send(),
                    decoration: const InputDecoration(
                      hintText: 'اكتب رسالتك أو طلب التذكير...',
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  onPressed: _sending ? null : () => _send(),
                  style: IconButton.styleFrom(
                    backgroundColor: AppTheme.teal,
                    foregroundColor: AppTheme.deepSpace,
                  ),
                  icon: _sending
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppTheme.deepSpace,
                          ),
                        )
                      : const Icon(Icons.send_rounded),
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
  }
}

class _TypingIndicatorBubble extends StatefulWidget {
  final bool takingLong;
  final String tipText;
  final double maxWidth;

  const _TypingIndicatorBubble({
    required this.takingLong,
    required this.tipText,
    required this.maxWidth,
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
    )..repeat();
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 5),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        constraints: BoxConstraints(maxWidth: widget.maxWidth),
        decoration: BoxDecoration(
          color: AppTheme.cardSurface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: AppTheme.teal.withValues(alpha: 0.28),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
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
                            decoration: const BoxDecoration(
                              color: AppTheme.teal,
                              shape: BoxShape.circle,
                            ),
                          ),
                        );
                      }),
                    );
                  },
                ),
                const SizedBox(width: 8),
                const Text(
                  'بيكتبلك...',
                  style: TextStyle(color: AppTheme.mutedText, fontSize: 12),
                ),
              ],
            ),
            if (widget.takingLong) ...[
              const SizedBox(height: 8),
              const Text(
                'قد يستغرق الرد وقتاً أطول قليلاً ⏳ — خد المعلومة دي على ما أخلص:',
                style: TextStyle(
                  color: AppTheme.coral,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 350),
                child: Text(
                  widget.tipText,
                  key: ValueKey(widget.tipText),
                  style: const TextStyle(
                    color: AppTheme.cream,
                    fontSize: 13,
                    height: 1.4,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _FormattedChatText extends StatelessWidget {
  final String content;

  const _FormattedChatText({required this.content});

  static String _normalizeMarkdownLines(String raw) {
    final lines = raw.split('\n');
    final out = <String>[];
    for (final line in lines) {
      var trimmed = line.replaceFirst(RegExp(r'^\s{0,3}#{1,6}\s+'), '');
      trimmed = trimmed.replaceFirst(RegExp(r'^\s*[-*]\s+'), '• ');
      out.add(trimmed);
    }
    return out.join('\n');
  }

  static List<TextSpan> _parseBoldSpans(String text, TextStyle baseStyle) {
    final spans = <TextSpan>[];
    final pattern = RegExp(r'\*\*(.+?)\*\*', dotAll: true);
    int lastEnd = 0;
    for (final match in pattern.allMatches(text)) {
      if (match.start > lastEnd) {
        spans.add(TextSpan(text: text.substring(lastEnd, match.start)));
      }
      final boldText = match.group(1) ?? '';
      spans.add(
        TextSpan(
          text: boldText,
          style: baseStyle.copyWith(
            fontWeight: FontWeight.w800,
            color: AppTheme.cream,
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
    final baseStyle = DefaultTextStyle.of(context).style.copyWith(
          height: 1.45,
          color: AppTheme.cream.withValues(alpha: 0.95),
        );
    final normalized = _normalizeMarkdownLines(content);
    return RichText(
      text: TextSpan(
        style: baseStyle,
        children: _parseBoldSpans(normalized, baseStyle),
      ),
    );
  }
}

class _QuickChip extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  const _QuickChip({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return ActionChip(
      visualDensity: VisualDensity.compact,
      label: Text(label, style: const TextStyle(fontSize: 12)),
      onPressed: onTap,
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
