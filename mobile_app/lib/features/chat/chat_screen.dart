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

  const ChatScreen({
    super.key,
    required this.apiClient,
    required this.user,
    this.onUserUpdated,
    required this.onRemindersOrMemoriesUpdated,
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
  CrisisSupportCard? _activeCrisisCard;

  bool get _isRoasting => widget.user.baselineRole == 'roasting_mum';

  @override
  void initState() {
    super.initState();
    _incognito = widget.user.incognitoDefault;
    _voiceGender = widget.user.voiceGender;
    _loadHistory();
  }

  @override
  void didUpdateWidget(ChatScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.user.voiceGender != widget.user.voiceGender) {
      _voiceGender = widget.user.voiceGender;
    }
  }

  @override
  void dispose() {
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

  Future<void> _toggleRoastingMode(bool enabled) async {
    if (_switchingRole) return;
    setState(() => _switchingRole = true);
    try {
      final nextRole = enabled ? 'roasting_mum' : 'warm_companion';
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
              enabled
                  ? 'تم تفعيل وضع العصبي / Roasting 🔥 جهّز نفسك للتهزيق اللطيف!'
                  : 'تم الرجوع للوضع الدافئ الودود ❤️',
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

  Future<void> _toggleVoiceGender() async {
    final nextVoice = _voiceGender == 'male' ? 'female' : 'male';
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
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 2),
            content: Text(
              nextVoice == 'male'
                  ? 'تم تحويل الصوت إلى: صوت ولد 👨'
                  : 'تم تحويل الصوت إلى: صوت بنت 👩',
            ),
          ),
        );
      }
    } catch (_) {
      // Keep local switch active even if network temporarily flickers
    }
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
        imageBase64: imageB64,
        imageMimeType: imageB64 != null ? imageMime : null,
        audioBase64: voiceAudio?.base64Data,
        audioMimeType: voiceAudio?.mimeType,
      );

      for (final rem in res.createdReminders) {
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

      if (res.createdReminders.isNotEmpty || res.savedMemories.isNotEmpty) {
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
          _activeCrisisCard = finalRes.crisisSupport;
          final persistedMsg = ChatMessageModel(
            id: 'reply-${DateTime.now().millisecondsSinceEpoch}',
            role: 'assistant',
            content: finalRes.reply,
            isIncognito: finalRes.isIncognito,
            createdAt: DateTime.now().toIso8601String(),
            crisisSupport: finalRes.crisisSupport,
            createdReminders: finalRes.createdReminders,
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

  @override
  Widget build(BuildContext context) {
    final screenW = MediaQuery.sizeOf(context).width;
    final bubbleMaxWidth =
        screenW >= 860 ? (screenW * 0.56).clamp(360.0, 620.0) : screenW * 0.78;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Builder(
            builder: (context) {
              final greetingCol = Column(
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
                  Text(
                    _isRoasting
                        ? 'وضع العصبي 🔥 شغّال'
                        : 'اسألني أو قل لي "فكرني..."',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: _isRoasting ? AppTheme.coral : AppTheme.mutedText,
                      fontSize: 11,
                    ),
                  ),
                ],
              );

              final headerChips = <Widget>[
                ActionChip(
                  visualDensity: VisualDensity.compact,
                  tooltip: 'تغيير صوت المرافق (ولد / بنت)',
                  avatar: Text(
                    _voiceGender == 'male' ? '👨' : '👩',
                    style: const TextStyle(fontSize: 13),
                  ),
                  label: Text(
                    _voiceGender == 'male' ? 'صوت ولد' : 'صوت بنت',
                    style: const TextStyle(fontSize: 11.5),
                  ),
                  onPressed: _toggleVoiceGender,
                ),
                FilterChip(
                  visualDensity: VisualDensity.compact,
                  selected: _isRoasting,
                  selectedColor: AppTheme.coral.withValues(alpha: 0.28),
                  label: const Text('العصبي 🔥', style: TextStyle(fontSize: 12)),
                  onSelected: _switchingRole ? null : _toggleRoastingMode,
                ),
                FilterChip(
                  visualDensity: VisualDensity.compact,
                  selected: _incognito,
                  label: Text(
                    _incognito ? 'الوضع المتخفي' : 'الذاكرة مفعّلة',
                    style: const TextStyle(fontSize: 12),
                  ),
                  avatar: Icon(
                    _incognito ? Icons.visibility_off : Icons.psychology_alt,
                    size: 15,
                  ),
                  onSelected: (v) => setState(() => _incognito = v),
                ),
              ];

              if (screenW < 640) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    greetingCol,
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: headerChips,
                    ),
                  ],
                );
              }

              return Row(
                children: [
                  Expanded(child: greetingCol),
                  headerChips[0],
                  const SizedBox(width: 6),
                  headerChips[1],
                  const SizedBox(width: 6),
                  headerChips[2],
                ],
              );
            },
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
                        return RepaintBoundary(
                          child: Align(
                            alignment: isUser
                                ? AlignmentDirectional.centerEnd
                                : AlignmentDirectional.centerStart,
                            child: Container(
                              margin: const EdgeInsets.symmetric(vertical: 4),
                              padding: const EdgeInsets.all(12),
                              constraints: BoxConstraints(maxWidth: bubbleMaxWidth),
                              decoration: BoxDecoration(
                                color: isUser
                                    ? AppTheme.coral.withValues(alpha: 0.22)
                                    : AppTheme.cardSurface,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.08),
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
                                  _FormattedChatText(content: msg.content),
                                  if (!isUser && msg.createdReminders.isNotEmpty) ...[
                                    const SizedBox(height: 8),
                                    ...msg.createdReminders.map(
                                      (rem) => Container(
                                        margin: const EdgeInsets.only(top: 6),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 8,
                                        ),
                                        decoration: BoxDecoration(
                                          color: AppTheme.teal.withValues(alpha: 0.14),
                                          borderRadius: BorderRadius.circular(12),
                                          border: Border.all(
                                            color: AppTheme.teal.withValues(alpha: 0.45),
                                          ),
                                        ),
                                        child: Row(
                                          children: [
                                            const Icon(
                                              Icons.alarm_on_rounded,
                                              color: AppTheme.teal,
                                              size: 18,
                                            ),
                                            const SizedBox(width: 8),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    '✅ تم حفظ التذكير في قائمتك: ${rem.title}',
                                                    style: const TextStyle(
                                                      fontSize: 12,
                                                      fontWeight: FontWeight.w700,
                                                      color: AppTheme.cream,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 2),
                                                  Text(
                                                    formatArabicDueDate(rem.dueAt),
                                                    style: const TextStyle(
                                                      fontSize: 11,
                                                      color: AppTheme.teal,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            IconButton(
                                              tooltip: 'أضف لتقويم Google',
                                              icon: const Icon(
                                                Icons.event_available_rounded,
                                                size: 18,
                                                color: AppTheme.teal,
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
                                      ),
                                    ),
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
                                    const SizedBox(height: 6),
                                    Align(
                                      alignment: AlignmentDirectional.centerEnd,
                                      child: InkWell(
                                        borderRadius: BorderRadius.circular(10),
                                        onTap: () => _toggleSpeakMessage(msg),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 4,
                                          ),
                                          decoration: BoxDecoration(
                                            color: (_speakingMsgId == msg.id
                                                    ? AppTheme.coral
                                                    : AppTheme.teal)
                                                .withValues(alpha: 0.14),
                                            borderRadius: BorderRadius.circular(10),
                                            border: Border.all(
                                              color: (_speakingMsgId == msg.id
                                                      ? AppTheme.coral
                                                      : AppTheme.teal)
                                                  .withValues(alpha: 0.35),
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              if (_loadingVoiceMsgId == msg.id) ...[
                                                const SizedBox(
                                                  width: 12,
                                                  height: 12,
                                                  child: CircularProgressIndicator(
                                                    strokeWidth: 2,
                                                    color: AppTheme.teal,
                                                  ),
                                                ),
                                                const SizedBox(width: 6),
                                                const Text(
                                                  'جاري تحضير الصوت...',
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    color: AppTheme.teal,
                                                  ),
                                                ),
                                              ] else if (_speakingMsgId == msg.id) ...[
                                                const VoiceWaveformBadge(
                                                  active: true,
                                                  color: AppTheme.coral,
                                                ),
                                                const SizedBox(width: 6),
                                                const Text(
                                                  'إيقاف',
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    color: AppTheme.coral,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                              ] else ...[
                                                const Icon(
                                                  Icons.volume_up_rounded,
                                                  size: 15,
                                                  color: AppTheme.teal,
                                                ),
                                                const SizedBox(width: 4),
                                                Text(
                                                  _voiceGender == 'male'
                                                      ? 'استماع 👨'
                                                      : 'استماع 👩',
                                                  style: const TextStyle(
                                                    fontSize: 11,
                                                    color: AppTheme.teal,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                              ],
                                            ],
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
                    backgroundColor: AppTheme.coral,
                    foregroundColor: AppTheme.midnight,
                  ),
                  icon: _sending
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.send_rounded),
                ),
              ],
            ),
          ),
        ),
      ],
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
