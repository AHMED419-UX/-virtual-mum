import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:http/http.dart' as http;

import '../models/models.dart';
import '../utils/arabic_date.dart';

class ApiCancelToken {
  bool _cancelled = false;
  final List<void Function()> _listeners = [];

  bool get isCancelled => _cancelled;

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    for (final fn in List<void Function()>.of(_listeners)) {
      try {
        fn();
      } catch (_) {}
    }
    _listeners.clear();
  }

  void onCancel(void Function() fn) {
    if (_cancelled) {
      fn();
    } else {
      _listeners.add(fn);
    }
  }
  void removeCancelListener(void Function() fn) {
    _listeners.remove(fn);
  }
}

class ApiCancelledException implements Exception {
  final String message;
  ApiCancelledException([this.message = 'تم إلغاء الطلب.']);

  @override
  String toString() => message;
}

class ApiException implements Exception {
  final int statusCode;
  final String message;

  ApiException(this.statusCode, this.message);

  @override
  String toString() => 'ApiException($statusCode): $message';
}

/// Converts low-level network/JSON exceptions into simple, user-friendly Arabic text.
String friendlyUiError(Object err, {String fallback = 'تعذر الاتصال، حاول مرة أخرى.'}) {
  if (err is ApiCancelledException) {
    return err.message;
  }
  if (err is ApiException) {
    final msg = err.message.trim();
    if (msg.isNotEmpty) return msg;
  }
  if (err is TimeoutException) {
    return 'الطلب استغرق وقتًا أطول من المعتاد، تأكد من الاتصال وحاول مرة أخرى.';
  }
  if (err is http.ClientException) {
    return 'تعذر الاتصال بالشبكة، تأكد من الإنترنت وحاول مرة أخرى.';
  }
  if (err is FormatException) {
    return 'تعذر قراءة استجابة الخادم حاليًا، حاول مرة أخرى.';
  }
  return fallback;
}

class ChatTurnResult {
  final String reply;
  final bool isIncognito;
  final String? threadId;
  final String? threadTitle;
  final String? detectedIntent;
  final String? detectedTone;
  final List<StructuredActionModel> structuredActions;
  final CrisisSupportCard? crisisSupport;
  final List<ReminderModel> createdReminders;
  final List<ReminderModel> updatedReminders;
  final List<String> deletedReminderIds;
  final StartSuggestionModel? startSuggestion;
  final PlanDraftModel? planDraft;
  final RecurrenceDraftModel? recurrenceDraft;
  final PreferenceSuggestionModel? preferenceSuggestion;
  final List<MemoryModel> savedMemories;
  final Map<String, dynamic> personaTraits;
  final int retrievedMemoryCount;
  final List<Map<String, dynamic>> emailNotifications;

  const ChatTurnResult({
    required this.reply,
    required this.isIncognito,
    this.threadId,
    this.threadTitle,
    this.detectedIntent,
    this.detectedTone,
    this.structuredActions = const [],
    this.crisisSupport,
    required this.createdReminders,
    this.updatedReminders = const [],
    this.deletedReminderIds = const [],
    this.startSuggestion,
    this.planDraft,
    this.recurrenceDraft,
    this.preferenceSuggestion,
    required this.savedMemories,
    required this.personaTraits,
    required this.retrievedMemoryCount,
    this.emailNotifications = const [],
  });

  factory ChatTurnResult.fromJson(Map<String, dynamic> json) {
    final parsedActions = ((json['structured_actions'] as List<dynamic>?) ?? const [])
        .map((e) => StructuredActionModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
    StructuredActionModel? focusAction;
    for (final act in parsedActions) {
      if (act.type == 'focus_start') {
        focusAction = act;
        break;
      }
    }
    var parsedStart = json['start_suggestion'] != null
        ? StartSuggestionModel.fromJson(
            Map<String, dynamic>.from(json['start_suggestion'] as Map),
          )
        : null;
    if (parsedStart == null && focusAction != null) {
      parsedStart = StartSuggestionModel(
        taskTitle: focusAction.taskTitle ?? focusAction.task ?? 'مهمتك الحالية',
        fullTaskContext: focusAction.fullTaskContext,
        stepText: focusAction.stepText ?? '',
        suggestedMinutes:
            focusAction.suggestedMinutes ?? focusAction.duration ?? 5,
        availableMinutes: focusAction.availableMinutes,
        sourceId: focusAction.sourceId,
      );
    } else if (parsedStart != null && focusAction != null) {
      parsedStart = StartSuggestionModel(
        needsTask: parsedStart.needsTask,
        question: parsedStart.question,
        taskTitle: (focusAction.taskTitle?.isNotEmpty == true)
            ? focusAction.taskTitle!
            : parsedStart.taskTitle,
        fullTaskContext:
            parsedStart.fullTaskContext ?? focusAction.fullTaskContext,
        stepText: parsedStart.stepText.isNotEmpty
            ? parsedStart.stepText
            : (focusAction.stepText ?? ''),
        suggestedMinutes:
            focusAction.suggestedMinutes ?? parsedStart.suggestedMinutes,
        availableMinutes:
            parsedStart.availableMinutes ?? focusAction.availableMinutes,
        sourceType: parsedStart.sourceType,
        sourceId: parsedStart.sourceId ?? focusAction.sourceId,
        shrinkLevel: parsedStart.shrinkLevel,
        candidates: parsedStart.candidates,
      );
    }
    return ChatTurnResult(
      reply: (json['reply'] as String?) ?? '',
      isIncognito: (json['is_incognito'] as bool?) ?? false,
      threadId: json['thread_id'] as String?,
      threadTitle: json['thread_title'] as String?,
      detectedIntent: json['detected_intent'] as String?,
      detectedTone: json['detected_tone'] as String?,
      structuredActions: parsedActions,
      crisisSupport: json['crisis_support'] != null
          ? CrisisSupportCard.fromJson(
              Map<String, dynamic>.from(json['crisis_support'] as Map),
            )
          : null,
      createdReminders: ((json['created_reminders'] as List<dynamic>?) ?? const [])
          .map((e) => ReminderModel.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      updatedReminders: ((json['updated_reminders'] as List<dynamic>?) ?? const [])
          .map((e) => ReminderModel.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      deletedReminderIds:
          ((json['deleted_reminder_ids'] as List<dynamic>?) ?? const [])
              .map((e) => e.toString())
              .toList(),
      startSuggestion: parsedStart,
      planDraft: json['plan_draft'] != null
          ? PlanDraftModel.fromJson(
              Map<String, dynamic>.from(json['plan_draft'] as Map),
            )
          : null,
      recurrenceDraft: json['recurrence_draft'] != null
          ? RecurrenceDraftModel.fromJson(
              Map<String, dynamic>.from(json['recurrence_draft'] as Map),
            )
          : null,
      preferenceSuggestion: json['preference_suggestion'] != null
          ? PreferenceSuggestionModel.fromJson(
              Map<String, dynamic>.from(json['preference_suggestion'] as Map),
            )
          : null,
      savedMemories: ((json['saved_memories'] as List<dynamic>?) ?? const [])
          .map((e) => MemoryModel.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      personaTraits: Map<String, dynamic>.from(
        (json['persona_traits'] as Map<dynamic, dynamic>?) ?? const {},
      ),
      retrievedMemoryCount: (json['retrieved_memory_count'] as int?) ?? 0,
      emailNotifications: ((json['email_notifications'] as List<dynamic>?) ?? const [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList(),
    );
  }
}

class ChatStreamEvent {
  final String type; // 'delta' | 'done'
  final String? textChunk;
  final ChatTurnResult? doneResult;

  const ChatStreamEvent._({
    required this.type,
    this.textChunk,
    this.doneResult,
  });

  factory ChatStreamEvent.delta(String text) =>
      ChatStreamEvent._(type: 'delta', textChunk: text);

  factory ChatStreamEvent.done(ChatTurnResult result) =>
      ChatStreamEvent._(type: 'done', doneResult: result);
}

class VirtualMumApiClient {
  static const Duration _defaultTimeout = Duration(seconds: 12);
  static const Duration _chatTimeout = Duration(seconds: 45);
  static const Duration _streamConnectTimeout = Duration(seconds: 18);
  static const Duration _streamChunkIdleTimeout = Duration(seconds: 22);
  static const Map<String, String> _jsonHeaders = {
    'Content-Type': 'application/json',
  };

  String baseUrl;
  String? sessionToken;
  void Function()? onUnauthorized;
  final http.Client _client;
  final bool _ownsClient;

  VirtualMumApiClient({
    required this.baseUrl,
    this.sessionToken,
    this.onUnauthorized,
    http.Client? client,
  })  : _client = client ?? http.Client(),
        _ownsClient = client == null;

  void _logDiagnostic(String method, String path, int? statusCode, String category) {
    assert(() {
      debugPrint('[VM-API] $method $path -> ${statusCode ?? 0} ($category)');
      return true;
    }());
  }

  Map<String, String> _headers({bool json = false}) {
    return {
      if (json) ..._jsonHeaders,
      if (sessionToken != null && sessionToken!.isNotEmpty)
        'Authorization': 'Bearer $sessionToken',
    };
  }

  Uri _uri(String path, [Map<String, String>? query]) {
    final normalized = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    return Uri.parse('$normalized$path').replace(queryParameters: query);
  }

  Future<http.Response> _get(String path, [Map<String, String>? query]) {
    return _client
        .get(_uri(path, query), headers: _headers())
        .timeout(_defaultTimeout);
  }

  Future<http.Response> _post(
    String path, {
    Object? body,
    Duration timeout = _defaultTimeout,
  }) {
    final hdrs = _headers(json: body != null);
    return _client
        .post(
          _uri(path),
          headers: hdrs.isNotEmpty ? hdrs : null,
          body: body != null ? jsonEncode(body) : null,
        )
        .timeout(timeout);
  }

  Future<http.Response> _patch(String path, {required Object body}) {
    return _client
        .patch(_uri(path), headers: _headers(json: true), body: jsonEncode(body))
        .timeout(_defaultTimeout);
  }

  Future<http.Response> _put(String path, {required Object body}) {
    return _client
        .put(_uri(path), headers: _headers(json: true), body: jsonEncode(body))
        .timeout(_defaultTimeout);
  }

  Future<http.Response> _delete(String path, [Map<String, String>? query]) {
    final hdrs = _headers();
    return _client
        .delete(_uri(path, query), headers: hdrs.isNotEmpty ? hdrs : null)
        .timeout(_defaultTimeout);
  }

  String _extractErrorMessage(dynamic rawDetail, int statusCode) {
    if (statusCode == 401) {
      return 'انتهت صلاحية الجلسة أو يلزم إعادة تسجيل الدخول.';
    }
    if (rawDetail is List && rawDetail.isNotEmpty) {
      final first = rawDetail.first;
      if (first is Map) {
        final loc = (first['loc'] as List?)?.join('.') ?? '';
        final msg = (first['msg'] ?? '').toString();
        if (loc.contains('age') && msg.contains('13')) {
          return 'الحد الأدنى للعمر المسموح به هو 13 عاماً.';
        }
        if (msg.isNotEmpty) return msg;
      }
    }
    if (rawDetail is String && rawDetail.trim().isNotEmpty) {
      if (rawDetail.contains('greater than or equal to 13')) {
        return 'الحد الأدنى للعمر المسموح به هو 13 عاماً.';
      }
      return rawDetail;
    }
    if (rawDetail != null) return rawDetail.toString();
    return 'تعذر إتمام الطلب ($statusCode)';
  }

  Map<String, dynamic> _decode(http.Response res) {
    final contentType = (res.headers['content-type'] ?? '').toLowerCase();
    final bodyText = utf8.decode(res.bodyBytes);
    final trimmed = bodyText.trim();
    final lowerHead = trimmed.length > 24
        ? trimmed.substring(0, 24).toLowerCase()
        : trimmed.toLowerCase();
    if (contentType.contains('text/html') ||
        lowerHead.startsWith('<!doctype') ||
        lowerHead.startsWith('<html')) {
      if (res.statusCode == 401 &&
          !(res.request?.url.path.endsWith('/exchange') ?? false)) {
        onUnauthorized?.call();
      }
      _logDiagnostic(
        res.request?.method ?? 'HTTP',
        res.request?.url.path ?? '',
        res.statusCode,
        'html_response',
      );
      final code = res.statusCode >= 400 ? res.statusCode : 502;
      final msg = res.statusCode == 404
          ? 'هذه الخدمة غير متاحة حاليًا على الخادم، جرّب تحديث الصفحة.'
          : 'تعذر قراءة استجابة الخادم حاليًا، جرّب مرة أخرى بعد لحظة.';
      throw ApiException(code, msg);
    }
    if (contentType.isNotEmpty &&
        !contentType.contains('json') &&
        trimmed.isNotEmpty &&
        !trimmed.startsWith('{') &&
        !trimmed.startsWith('[')) {
      _logDiagnostic(
        res.request?.method ?? 'HTTP',
        res.request?.url.path ?? '',
        res.statusCode,
        'non_json_content_type',
      );
      final code = res.statusCode >= 400 ? res.statusCode : 502;
      final msg = res.statusCode == 404
          ? 'هذه الخدمة غير متاحة حاليًا على الخادم، جرّب تحديث الصفحة.'
          : 'تعذر قراءة استجابة الخادم حاليًا، جرّب مرة أخرى بعد لحظة.';
      throw ApiException(code, msg);
    }
    dynamic decoded;
    if (trimmed.isEmpty) {
      decoded = <String, dynamic>{};
    } else {
      try {
        decoded = jsonDecode(trimmed);
      } on FormatException {
        if (res.statusCode == 401 &&
            !(res.request?.url.path.endsWith('/exchange') ?? false)) {
          onUnauthorized?.call();
        }
        _logDiagnostic(
          res.request?.method ?? 'HTTP',
          res.request?.url.path ?? '',
          res.statusCode,
          'invalid_json',
        );
        final code = res.statusCode >= 400 ? res.statusCode : 502;
        final msg = res.statusCode == 404
            ? 'هذه الخدمة غير متاحة حاليًا على الخادم، جرّب تحديث الصفحة.'
            : 'تعذر قراءة استجابة الخادم حاليًا، جرّب مرة أخرى بعد لحظة.';
        throw ApiException(code, msg);
      }
    }
    if (res.statusCode >= 400) {
      if (res.statusCode == 401 &&
          !(res.request?.url.path.endsWith('/exchange') ?? false)) {
        onUnauthorized?.call();
      }
      final rawDetail = decoded is Map ? decoded['detail'] : null;
      throw ApiException(
        res.statusCode,
        _extractErrorMessage(rawDetail, res.statusCode),
      );
    }
    if (decoded is! Map) {
      throw ApiException(502, 'تنسيق استجابة غير متوقع من الخادم، حاول مرة أخرى.');
    }
    return Map<String, dynamic>.from(decoded);
  }

  Future<Map<String, dynamic>> health() async {
    final res = await _get('/health');
    return _decode(res);
  }

  Future<Map<String, dynamic>> getAuthConfig() async {
    final res = await _get('/auth/config');
    return _decode(res);
  }

  Uri buildGoogleLoginUri({
    String? linkUserId,
    String locale = 'ar_eg',
    String baselineRole = 'warm_companion',
    String userGender = 'unspecified',
    int? age,
    String voiceGender = 'female',
    bool termsAccepted = false,
    String? redirectOrigin,
  }) {
    final params = <String, String>{
      'locale': locale,
      'baseline_role': baselineRole,
      'user_gender': userGender,
      'voice_gender': voiceGender,
      'terms_accepted': termsAccepted.toString(),
    };
    if (age != null) {
      params['age'] = age.toString();
    }
    if (linkUserId != null && linkUserId.isNotEmpty) {
      params['link_user_id'] = linkUserId;
    }
    if (redirectOrigin != null && redirectOrigin.isNotEmpty) {
      params['redirect_origin'] = redirectOrigin;
    }
    return _uri('/auth/google/login', params);
  }

  Future<UserProfile> exchangeGoogleToken(String token) async {
    final res = await _post('/auth/google/exchange', body: {'token': token});
    final data = _decode(res);
    if (data['access_token'] is String && (data['access_token'] as String).isNotEmpty) {
      sessionToken = data['access_token'] as String;
    }
    return UserProfile.fromJson(Map<String, dynamic>.from(data['user'] as Map));
  }

  Future<UserProfile> createUser({
    required String displayName,
    required String locale,
    required String baselineRole,
    required bool radarOptIn,
    required bool locationConsent,
    String? email,
    String? notificationEmail,
    bool emailNotifications = false,
    bool ageVerified18 = false,
    String userGender = 'unspecified',
    int? age,
    String voiceGender = 'female',
    bool termsAccepted = true,
    bool guardianConsent = false,
  }) async {
    final res = await _post(
      '/users',
      body: {
        'display_name': displayName,
        'locale': locale,
        'baseline_role': baselineRole,
        'user_gender': userGender,
        'age': ?age,
        'voice_gender': voiceGender,
        'radar_opt_in': radarOptIn,
        'location_consent': locationConsent,
        'age_verified_18': ageVerified18,
        'terms_accepted': termsAccepted,
        'guardian_consent': guardianConsent,
        if (email != null && email.isNotEmpty) 'email': email,
        if (notificationEmail != null && notificationEmail.isNotEmpty)
          'notification_email': notificationEmail,
        'email_notifications': emailNotifications,
      },
    );
    final data = _decode(res);
    if (data['access_token'] is String && (data['access_token'] as String).isNotEmpty) {
      sessionToken = data['access_token'] as String;
    }
    return UserProfile.fromJson(Map<String, dynamic>.from(data['user'] as Map));
  }

  Future<UserProfile> updateEmailSettings(
    String userId, {
    String? notificationEmail,
    bool? emailNotifications,
  }) async {
    final res = await _patch(
      '/users/$userId/email-settings',
      body: {
        'notification_email': ?notificationEmail,
        'email_notifications': ?emailNotifications,
      },
    );
    final data = _decode(res);
    return UserProfile.fromJson(Map<String, dynamic>.from(data['user'] as Map));
  }

  Future<Map<String, dynamic>> sendTestEmail(String userId) async {
    final res = await _post('/users/$userId/email-test');
    return _decode(res);
  }

  Future<UserProfile> getUser(String userId) async {
    final res = await _get('/users/$userId');
    final data = _decode(res);
    return UserProfile.fromJson(Map<String, dynamic>.from(data['user'] as Map));
  }

  Future<UserProfile> updateConsents(
    String userId, {
    bool? radarOptIn,
    bool? incognitoDefault,
    bool? locationConsent,
    bool? ageVerified18,
    bool? radarNightHide,
    String? userGender,
    int? age,
    String? voiceGender,
    bool? guardianConsent,
    bool? termsAccepted,
  }) async {
    final res = await _patch(
      '/users/$userId/consent',
      body: {
        'radar_opt_in': ?radarOptIn,
        'incognito_default': ?incognitoDefault,
        'location_consent': ?locationConsent,
        'age_verified_18': ?ageVerified18,
        'radar_night_hide': ?radarNightHide,
        'user_gender': ?userGender,
        'age': ?age,
        'voice_gender': ?voiceGender,
        'guardian_consent': ?guardianConsent,
        'terms_accepted': ?termsAccepted,
      },
    );
    final data = _decode(res);
    return UserProfile.fromJson(Map<String, dynamic>.from(data['user'] as Map));
  }

  Future<Map<String, dynamic>> synthesizeSpeech({
    String? userId,
    required String text,
    String voiceGender = 'female',
    String? baselineRole,
    String? locale,
  }) async {
    final res = await _post(
      '/tts',
      timeout: const Duration(seconds: 25),
      body: {
        'user_id': ?userId,
        'text': text,
        'voice_gender': voiceGender,
        'baseline_role': ?baselineRole,
        'locale': ?locale,
      },
    );
    return _decode(res);
  }

  Future<List<ChatThreadModel>> listChatThreads(
    String userId, {
    int limit = 40,
  }) async {
    final res = await _get('/users/$userId/chat-threads', {'limit': '$limit'});
    final data = _decode(res);
    return ((data['threads'] as List<dynamic>?) ?? const [])
        .map((e) => ChatThreadModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<ChatThreadModel> createChatThread(
    String userId, {
    String? title,
  }) async {
    final res = await _post(
      '/chat/threads',
      body: {
        'user_id': userId,
        if (title != null && title.trim().isNotEmpty) 'title': title.trim(),
      },
    );
    final data = _decode(res);
    final raw = (data['thread'] as Map?) ?? data;
    return ChatThreadModel.fromJson(Map<String, dynamic>.from(raw));
  }

  Future<ChatThreadModel> renameChatThread({
    required String threadId,
    required String userId,
    required String title,
  }) async {
    final res = await _patch(
      '/chat/threads/$threadId',
      body: {'user_id': userId, 'title': title.trim()},
    );
    final data = _decode(res);
    final raw = (data['thread'] as Map?) ?? data;
    return ChatThreadModel.fromJson(Map<String, dynamic>.from(raw));
  }

  Future<void> deleteChatThread({
    required String threadId,
    required String userId,
  }) async {
    final res = await _delete('/chat/threads/$threadId', {'user_id': userId});
    _decode(res);
  }

  Future<List<ChatMessageModel>> getMessages(
    String userId, {
    int limit = 60,
    String? threadId,
  }) async {
    final query = <String, String>{
      'limit': '$limit',
      if (threadId != null && threadId.isNotEmpty) 'thread_id': threadId,
    };
    final res = await _get('/users/$userId/messages', query);
    final data = _decode(res);
    return ((data['messages'] as List<dynamic>?) ?? const [])
        .map((e) => ChatMessageModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<void> clearMessages(String userId, {String? threadId}) async {
    final res = await _delete(
      '/users/$userId/messages',
      threadId != null && threadId.isNotEmpty ? {'thread_id': threadId} : null,
    );
    _decode(res);
  }

  Future<ChatTurnResult> sendChat({
    required String userId,
    required String message,
    String? threadId,
    bool? isIncognito,
    bool? notificationsReady,
    String? clientRequestId,
    String? imageBase64,
    String? imageMimeType,
    String? audioBase64,
    String? audioMimeType,
  }) async {
    final res = await _post(
      '/chat',
      timeout: _chatTimeout,
      body: {
        'user_id': userId,
        'message': message,
        if (threadId != null && threadId.isNotEmpty) 'thread_id': threadId,
        'is_incognito': ?isIncognito,
        'notifications_ready': ?notificationsReady,
        'client_request_id': ?clientRequestId,
        'image_base64': ?imageBase64,
        'image_mime_type': ?imageMimeType,
        'audio_base64': ?audioBase64,
        'audio_mime_type': ?audioMimeType,
        'client_timezone_iso': formatLocalIsoWithOffset(DateTime.now()),
      },
    );
    return ChatTurnResult.fromJson(_decode(res));
  }

  Stream<ChatStreamEvent> streamChat({
    required String userId,
    required String message,
    String? threadId,
    bool? isIncognito,
    bool? notificationsReady,
    String? clientRequestId,
    String? imageBase64,
    String? imageMimeType,
    String? audioBase64,
    String? audioMimeType,
    ApiCancelToken? cancelToken,
  }) async* {
    if (cancelToken?.isCancelled == true) {
      throw ApiCancelledException();
    }
    final reqClient = _ownsClient ? http.Client() : _client;
    cancelToken?.onCancel(() {
      if (_ownsClient) {
        try {
          reqClient.close();
        } catch (_) {}
      }
    });
    final req = http.Request('POST', _uri('/chat/stream'));
    req.headers.addAll(_headers(json: true));
    req.body = jsonEncode({
      'user_id': userId,
      'message': message,
      if (threadId != null && threadId.isNotEmpty) 'thread_id': threadId,
      'is_incognito': ?isIncognito,
      'notifications_ready': ?notificationsReady,
      'client_request_id': ?clientRequestId,
      'image_base64': ?imageBase64,
      'image_mime_type': ?imageMimeType,
      'audio_base64': ?audioBase64,
      'audio_mime_type': ?audioMimeType,
      'client_timezone_iso': formatLocalIsoWithOffset(DateTime.now()),
    });
    final cancelSignal = Completer<void>();
    void onStreamCancel() {
      if (!cancelSignal.isCompleted) cancelSignal.complete();
    }
    cancelToken?.onCancel(onStreamCancel);
    try {
      final streamed = await Future.any<http.StreamedResponse?>([
        reqClient.send(req),
        cancelSignal.future.then((_) => null),
      ]).timeout(_streamConnectTimeout);
      if (cancelToken?.isCancelled == true || streamed == null) {
        throw ApiCancelledException();
      }
      if (streamed.statusCode >= 400) {
        if (streamed.statusCode == 401) {
          onUnauthorized?.call();
        }
        _logDiagnostic('POST', '/chat/stream', streamed.statusCode, 'stream_http_error');
        throw ApiException(streamed.statusCode, 'تعذر بدء البث المباشر');
      }
      final ct = (streamed.headers['content-type'] ?? '').toLowerCase();
      if (ct.contains('text/html')) {
        _logDiagnostic('POST', '/chat/stream', 502, 'stream_html_body');
        throw ApiException(502, 'تعذر الاتصال بالخادم، حاول مرة أخرى.');
      }
      final controller = StreamController<ChatStreamEvent>();
      Timer? idleTimer;
      StreamSubscription<String>? sub;
      var closed = false;
      late void Function() onCancelled;

      void finishClean([Object? err]) {
        if (closed) return;
        closed = true;
        idleTimer?.cancel();
        cancelToken?.removeCancelListener(onCancelled);
        if (err != null && !controller.isClosed) {
          controller.addError(err);
        }
        if (!controller.isClosed) {
          controller.close();
        }
      }

      onCancelled = () {
        sub?.cancel();
        finishClean(ApiCancelledException());
      };

      void resetIdleTimer() {
        idleTimer?.cancel();
        idleTimer = Timer(_streamChunkIdleTimeout, () {
          sub?.cancel();
          if (_ownsClient) {
            try {
              reqClient.close();
            } catch (_) {}
          }
          finishClean(
            TimeoutException('انقطع الاتصال بالبث المباشر أثناء الانتظار.', _streamChunkIdleTimeout),
          );
        });
      }

      // Wire cancellation and stream subscription cleanly
      sub = streamed.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen(
            (line) {
              resetIdleTimer();
              if (cancelToken?.isCancelled == true) {
                onCancelled();
                return;
              }
              final trimmed = line.trim();
              if (!trimmed.startsWith('data:')) return;
              final rawJson = trimmed.substring(5).trim();
              if (rawJson.isEmpty) return;
              try {
                final parsed = Map<String, dynamic>.from(jsonDecode(rawJson) as Map);
                final evType = parsed['type'] as String?;
                if (evType == 'delta') {
                  final chunk = (parsed['text'] as String?) ?? '';
                  if (chunk.isNotEmpty && !controller.isClosed) {
                    controller.add(ChatStreamEvent.delta(chunk));
                  }
                } else if (evType == 'done' && parsed['response'] is Map) {
                  if (!controller.isClosed) {
                    controller.add(
                      ChatStreamEvent.done(
                        ChatTurnResult.fromJson(
                          Map<String, dynamic>.from(parsed['response'] as Map),
                        ),
                      ),
                    );
                  }
                } else if (evType == 'error') {
                  finishClean(
                    ApiException(503, (parsed['detail'] ?? 'تعذر إكمال الرد، حاول مرة أخرى.').toString()),
                  );
                }
              } catch (e) {
                finishClean(e);
              }
            },
            onError: (Object err) => finishClean(err),
            onDone: () => finishClean(),
            cancelOnError: true,
          );
      controller.onCancel = () {
        idleTimer?.cancel();
        cancelToken?.removeCancelListener(onCancelled);
        sub?.cancel();
      };
      // Replace connect cancel listener with stream listener cleanly
      cancelToken?.removeCancelListener(onStreamCancel);
      cancelToken?.onCancel(onCancelled);
      resetIdleTimer();
      yield* controller.stream;
    } on ApiCancelledException {
      rethrow;
    } catch (e) {
      if (cancelToken?.isCancelled == true) {
        throw ApiCancelledException();
      }
      rethrow;
    } finally {
      cancelToken?.removeCancelListener(onStreamCancel);
      if (_ownsClient) {
        try {
          reqClient.close();
        } catch (_) {}
      }
    }
  }

  Future<List<ReminderModel>> getReminders(String userId) async {
    final res = await _get('/users/$userId/reminders');
    final data = _decode(res);
    return ((data['reminders'] as List<dynamic>?) ?? const [])
        .map((e) => ReminderModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<Map<String, dynamic>> createReminderWithStatus({
    required String userId,
    required String title,
    required String dueAtIso,
    String? notes,
    String? clientRequestId,
  }) async {
    final res = await _post(
      '/reminders',
      body: {
        'user_id': userId,
        'title': title,
        'due_at': dueAtIso,
        'notes': ?notes,
        'client_request_id': ?clientRequestId,
      },
    );
    return _decode(res);
  }

  Future<ReminderModel> createReminder({
    required String userId,
    required String title,
    required String dueAtIso,
    String? notes,
    String? clientRequestId,
  }) async {
    final data = await createReminderWithStatus(
      userId: userId,
      title: title,
      dueAtIso: dueAtIso,
      notes: notes,
      clientRequestId: clientRequestId,
    );
    return ReminderModel.fromJson(Map<String, dynamic>.from(data['reminder'] as Map));
  }

  Future<ReminderModel> updateReminder(
    String reminderId, {
    String? title,
    String? dueAtIso,
    String? notes,
  }) async {
    final res = await _patch(
      '/reminders/$reminderId',
      body: {
        'title': ?title,
        'due_at': ?dueAtIso,
        'notes': ?notes,
      },
    );
    final data = _decode(res);
    return ReminderModel.fromJson(Map<String, dynamic>.from(data['reminder'] as Map));
  }

  Future<ReminderModel> saveReminderSteps({
    required String reminderId,
    required List<TaskStepModel> steps,
  }) async {
    final res = await _patch(
      '/reminders/$reminderId/steps',
      body: {'steps': steps.map((s) => s.toJson()).toList()},
    );
    final data = _decode(res);
    return ReminderModel.fromJson(
      Map<String, dynamic>.from(data['reminder'] as Map),
    );
  }

  Future<void> deleteReminder(String reminderId) async {
    final res = await _delete('/reminders/$reminderId');
    _decode(res);
  }

  Future<void> clearMemories(String userId) async {
    final res = await _delete('/users/$userId/memories');
    _decode(res);
  }

  Future<Map<String, dynamic>> sendReminderEmail(String reminderId) async {
    final res = await _post('/reminders/$reminderId/send-email');
    return _decode(res);
  }

  Future<Map<String, dynamic>> reminderAction({
    required String reminderId,
    required String action,
    int snoozeMinutes = 15,
    String? customDueAtIso,
    bool? notificationsReady,
  }) async {
    final res = await _post(
      '/reminders/$reminderId/action',
      body: {
        'action': action,
        'snooze_minutes': snoozeMinutes,
        'custom_due_at_iso': ?customDueAtIso,
        'notifications_ready': ?notificationsReady,
      },
    );
    return _decode(res);
  }

  Future<PersonaProfile> getPersona(String userId) async {
    final res = await _get('/users/$userId/persona');
    return PersonaProfile.fromJson(_decode(res));
  }

  Future<PersonaProfile> resetPersona(String userId) async {
    final res = await _post('/users/$userId/persona/reset');
    return PersonaProfile.fromJson(_decode(res));
  }

  Future<UserProfile> updateBaselineRole(
    String userId,
    String baselineRole,
  ) async {
    final res = await _patch(
      '/users/$userId/persona/baseline',
      body: {'baseline_role': baselineRole},
    );
    final data = _decode(res);
    return UserProfile.fromJson(Map<String, dynamic>.from(data['user'] as Map));
  }

  Future<List<MemoryModel>> getMemories(String userId) async {
    final res = await _get('/users/$userId/memories');
    final data = _decode(res);
    return ((data['memories'] as List<dynamic>?) ?? const [])
        .map((e) => MemoryModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<MemoryModel> createMemory({
    required String userId,
    required String category,
    required String content,
    int importance = 4,
  }) async {
    final res = await _post(
      '/memories',
      body: {
        'user_id': userId,
        'category': category,
        'content': content,
        'importance': importance,
        'user_verified': true,
      },
    );
    final data = _decode(res);
    return MemoryModel.fromJson(Map<String, dynamic>.from(data['memory'] as Map));
  }

  Future<MemoryModel> updateMemory(String memoryId, String content) async {
    final res = await _patch(
      '/memories/$memoryId',
      body: {'content': content, 'user_verified': true},
    );
    final data = _decode(res);
    return MemoryModel.fromJson(Map<String, dynamic>.from(data['memory'] as Map));
  }

  Future<void> deleteMemory(String memoryId) async {
    final res = await _delete('/memories/$memoryId');
    _decode(res);
  }

  Future<List<EmergencyContactModel>> getEmergencyContacts(String userId) async {
    final res = await _get('/users/$userId/emergency-contacts');
    final data = _decode(res);
    return ((data['contacts'] as List<dynamic>?) ?? const [])
        .map((e) => EmergencyContactModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<EmergencyContactModel> addEmergencyContact({
    required String userId,
    required String contactName,
    required String phoneNumber,
    String? relation,
  }) async {
    final res = await _post(
      '/emergency-contacts',
      body: {
        'user_id': userId,
        'contact_name': contactName,
        'phone_number': phoneNumber,
        'relation': ?relation,
      },
    );
    final data = _decode(res);
    return EmergencyContactModel.fromJson(
      Map<String, dynamic>.from(data['contact'] as Map),
    );
  }

  Future<void> deleteEmergencyContact(String contactId) async {
    final res = await _delete('/emergency-contacts/$contactId');
    _decode(res);
  }

  Future<Map<String, dynamic>> triggerSos({
    required String userId,
    required double latitude,
    required double longitude,
    required bool locationConsentConfirmed,
    String? customMessage,
  }) async {
    final res = await _post(
      '/sos/trigger',
      body: {
        'user_id': userId,
        'latitude': latitude,
        'longitude': longitude,
        'location_consent_confirmed': locationConsentConfirmed,
        'custom_message': ?customMessage,
      },
    );
    return _decode(res);
  }

  Future<Map<String, dynamic>> updateRadarPresence({
    required String userId,
    required double latitude,
    required double longitude,
    String? currentGoal,
    required bool isVisible,
  }) async {
    final res = await _post(
      '/radar/presence',
      body: {
        'user_id': userId,
        'latitude': latitude,
        'longitude': longitude,
        'current_goal': ?currentGoal,
        'is_visible': isVisible,
      },
    );
    return _decode(res);
  }

  Future<List<NearbyUserModel>> discoverNearby({
    required String userId,
    required double latitude,
    required double longitude,
  }) async {
    final res = await _get('/radar/nearby', {
      'user_id': userId,
      'latitude': latitude.toString(),
      'longitude': longitude.toString(),
    });
    final data = _decode(res);
    return ((data['nearby_users'] as List<dynamic>?) ?? const [])
        .map((e) => NearbyUserModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<void> sendFriendRequest({
    required String requesterId,
    required String addresseeId,
  }) async {
    final res = await _post(
      '/friends/request',
      body: {
        'requester_id': requesterId,
        'addressee_id': addresseeId,
      },
    );
    _decode(res);
  }

  Future<List<FriendshipModel>> listFriends(String userId) async {
    final res = await _get('/users/$userId/friends');
    final data = _decode(res);
    return ((data['friendships'] as List<dynamic>?) ?? const [])
        .map((e) => FriendshipModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<void> respondFriendRequest({
    required String friendshipId,
    required String userId,
    required String decision,
  }) async {
    final res = await _post(
      '/friends/$friendshipId/respond',
      body: {'user_id': userId, 'decision': decision},
    );
    _decode(res);
  }

  Future<void> updateLocationSharing({
    required String friendshipId,
    required String userId,
    required bool shareExactLocation,
    int durationMinutes = 30,
  }) async {
    final res = await _patch(
      '/friends/$friendshipId/location-sharing',
      body: {
        'user_id': userId,
        'share_exact_location': shareExactLocation,
        'duration_minutes': durationMinutes,
      },
    );
    _decode(res);
  }

  Future<SharedGoalModel> createGoal({
    required String userId,
    required String title,
    String category = 'study',
  }) async {
    final res = await _post(
      '/goals',
      body: {
        'user_id': userId,
        'title': title,
        'category': category,
      },
    );
    final data = _decode(res);
    return SharedGoalModel.fromJson(Map<String, dynamic>.from(data['goal'] as Map));
  }

  Future<List<SharedGoalModel>> listGoals(String userId) async {
    final res = await _get('/users/$userId/goals');
    final data = _decode(res);
    return ((data['goals'] as List<dynamic>?) ?? const [])
        .map((e) => SharedGoalModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  // --- Radar Safety (Block & Report) ---
  Future<void> blockRadarUser({
    required String userId,
    required String targetUserId,
  }) async {
    final res = await _post(
      '/radar/block',
      body: {'user_id': userId, 'target_user_id': targetUserId},
    );
    _decode(res);
  }

  Future<void> unblockRadarUser({
    required String userId,
    required String targetUserId,
  }) async {
    final res = await _delete('/radar/block/$targetUserId', {'user_id': userId});
    _decode(res);
  }

  Future<List<BlockedUserModel>> listBlockedUsers(String userId) async {
    final res = await _get('/users/$userId/blocks');
    final data = _decode(res);
    return ((data['blocks'] as List<dynamic>?) ?? const [])
        .map((e) => BlockedUserModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<void> reportRadarUser({
    required String reporterId,
    required String targetUserId,
    required String reason,
    String? details,
    bool alsoBlock = true,
  }) async {
    final res = await _post(
      '/radar/report',
      body: {
        'reporter_id': reporterId,
        'target_user_id': targetUserId,
        'reason': reason,
        'details': ?details,
        'also_block': alsoBlock,
      },
    );
    _decode(res);
  }

  // --- Web Push & Due Scheduler ---
  Future<String> getVapidPublicKey() async {
    final res = await _get('/push/vapid-public-key');
    final data = _decode(res);
    return (data['public_key'] as String?) ?? '';
  }

  Future<void> subscribeWebPush({
    required String userId,
    required String endpoint,
    required String p256dh,
    required String auth,
    String? userAgent,
  }) async {
    final res = await _post(
      '/push/subscribe',
      body: {
        'user_id': userId,
        'endpoint': endpoint,
        'p256dh': p256dh,
        'auth': auth,
        'user_agent': ?userAgent,
      },
    );
    _decode(res);
  }

  Future<Map<String, dynamic>> sendTestPush(String userId) async {
    final res = await _post('/users/$userId/push-test');
    return _decode(res);
  }

  Future<Map<String, dynamic>> dispatchDueReminders() async {
    final res = await _post('/cron/dispatch-due');
    return _decode(res);
  }

  Future<Map<String, dynamic>> checkDueReminders(String userId) async {
    final res = await _post('/users/$userId/check-due-reminders');
    return _decode(res);
  }

  Future<String> exportRemindersIcsRaw(String userId) async {
    final res = await _get('/users/$userId/reminders/calendar.ics');
    if (res.statusCode >= 400) {
      if (res.statusCode == 401) onUnauthorized?.call();
      throw ApiException(res.statusCode, 'تعذر تصدير التقويم');
    }
    return utf8.decode(res.bodyBytes);
  }

  // --- Daily Brief, Mood Journal, Weekly Insights & Habits ---
  Future<DailyBriefModel> getDailyBrief(String userId) async {
    final res = await _get('/users/$userId/daily-brief');
    return DailyBriefModel.fromJson(_decode(res));
  }

  Future<MoodLogModel> createMoodLog({
    required String userId,
    required String mood,
    int energy = 3,
    String? note,
  }) async {
    final res = await _post(
      '/moods',
      body: {
        'user_id': userId,
        'mood': mood,
        'energy': energy,
        'note': ?note,
      },
    );
    final data = _decode(res);
    return MoodLogModel.fromJson(Map<String, dynamic>.from(data['mood'] as Map));
  }

  Future<List<MoodLogModel>> listMoodLogs(String userId) async {
    final res = await _get('/users/$userId/moods');
    final data = _decode(res);
    return ((data['moods'] as List<dynamic>?) ?? const [])
        .map((e) => MoodLogModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<WeeklyInsightsModel> getWeeklyInsights(String userId) async {
    final res = await _get('/users/$userId/insights/weekly');
    final data = _decode(res);
    return WeeklyInsightsModel.fromJson(
      Map<String, dynamic>.from(data['insights'] as Map),
    );
  }

  Future<HabitModel> createHabit({
    required String userId,
    required String title,
    String frequency = 'daily',
  }) async {
    final res = await _post(
      '/habits',
      body: {'user_id': userId, 'title': title, 'frequency': frequency},
    );
    final data = _decode(res);
    return HabitModel.fromJson(Map<String, dynamic>.from(data['habit'] as Map));
  }

  Future<List<HabitModel>> listHabits(String userId) async {
    final res = await _get('/users/$userId/habits');
    final data = _decode(res);
    return ((data['habits'] as List<dynamic>?) ?? const [])
        .map((e) => HabitModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<HabitCheckinResult> checkinHabit(String habitId, {String? localDate}) async {
    final res = await _post(
      '/habits/$habitId/checkin',
      body: {'local_date': ?localDate},
    );
    final data = _decode(res);
    return HabitCheckinResult(
      habit: HabitModel.fromJson(Map<String, dynamic>.from(data['habit'] as Map)),
      milestoneMessage: data['milestone_message'] as String?,
    );
  }

  Future<void> deleteHabit(String habitId) async {
    final res = await _delete('/habits/$habitId');
    _decode(res);
  }

  // --- Privacy Export/Delete & Admin Analytics ---
  Future<String> exportUserDataRaw(String userId) async {
    final res = await _get('/users/$userId/export');
    if (res.statusCode >= 400) {
      throw ApiException(res.statusCode, 'تعذر تصدير البيانات');
    }
    return utf8.decode(res.bodyBytes);
  }

  Future<void> deleteUserAccount(String userId) async {
    final res = await _delete('/users/$userId');
    _decode(res);
  }

  Future<Map<String, dynamic>> submitContactMessage({
    String? userId,
    required String name,
    String? email,
    required String category,
    required String message,
  }) async {
    final res = await _post(
      '/contact',
      body: {
        'user_id': ?userId,
        'name': name,
        'email': ?email,
        'category': category,
        'message': message,
      },
    );
    return _decode(res);
  }

  // --- Editable Daily Task List & Azkar Tracker ---
  Future<DailyPlanDayModel> getDailyPlan(
    String userId, {
    String? planDate,
  }) async {
    final res = await _get(
      '/users/$userId/daily-plan',
      planDate != null ? {'plan_date': planDate} : null,
    );
    return DailyPlanDayModel.fromJson(_decode(res));
  }

  Future<DailyPlanDayModel> saveDailyPlan({
    required String userId,
    required String planDate,
    required List<DailyPlanItemModel> items,
    int? timezoneOffsetMinutes,
  }) async {
    final res = await _put(
      '/users/$userId/daily-plan',
      body: {
        'plan_date': planDate,
        'items': items.map((e) => e.toInputJson()).toList(),
        'timezone_offset_minutes': ?timezoneOffsetMinutes,
      },
    );
    return DailyPlanDayModel.fromJson(_decode(res));
  }

  Future<DailyPlanItemModel> toggleDailyPlanItemDone({
    required String userId,
    required String itemId,
    required bool isDone,
  }) async {
    final res = await _patch(
      '/users/$userId/daily-plan/items/$itemId',
      body: {'is_done': isDone},
    );
    final data = _decode(res);
    return DailyPlanItemModel.fromJson(
      Map<String, dynamic>.from(data['item'] as Map),
    );
  }

  Future<List<TaskStepModel>> suggestTaskBreakdown({
    required String userId,
    required String taskTitle,
    String sourceType = 'chat',
    String? sourceId,
  }) async {
    final res = await _post(
      '/users/$userId/tasks/breakdown',
      body: {
        'task_title': taskTitle,
        'source_type': sourceType,
        'source_id': ?sourceId,
      },
    );
    final data = _decode(res);
    return ((data['steps'] as List<dynamic>?) ?? const [])
        .map((e) => TaskStepModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<DailyPlanItemModel> saveDailyPlanItemSteps({
    required String userId,
    required String itemId,
    required List<TaskStepModel> steps,
  }) async {
    final res = await _patch(
      '/users/$userId/daily-plan/items/$itemId/steps',
      body: {'steps': steps.map((s) => s.toJson()).toList()},
    );
    final data = _decode(res);
    return DailyPlanItemModel.fromJson(
      Map<String, dynamic>.from(data['item'] as Map),
    );
  }

  Future<DailyPlanItemModel> rolloverDailyPlanItem({
    required String userId,
    required String itemId,
    required String targetDate,
    int? timezoneOffsetMinutes,
  }) async {
    final res = await _post(
      '/users/$userId/daily-plan/items/$itemId/rollover',
      body: {
        'target_date': targetDate,
        'timezone_offset_minutes': ?timezoneOffsetMinutes,
      },
    );
    final data = _decode(res);
    return DailyPlanItemModel.fromJson(
      Map<String, dynamic>.from(data['item'] as Map),
    );
  }

  Future<DailyClosureSummaryModel> getDailyClosure(
    String userId, {
    String? planDate,
  }) async {
    final q = <String, String>{
      'timezone_offset_minutes': '${DateTime.now().timeZoneOffset.inMinutes}',
      if (planDate != null && planDate.isNotEmpty) 'plan_date': planDate,
    };
    final res = await _get('/users/$userId/daily-closure', q);
    return DailyClosureSummaryModel.fromJson(_decode(res));
  }

  Future<DailyClosureSummaryModel> saveDailyClosure({
    required String userId,
    required String planDate,
    required List<Map<String, dynamic>> decisions,
    required List<Map<String, dynamic>> tomorrowPriorities,
    String? note,
    int? timezoneOffsetMinutes,
  }) async {
    final res = await _post(
      '/users/$userId/daily-closure',
      body: {
        'plan_date': planDate,
        'decisions': decisions,
        'tomorrow_priorities': tomorrowPriorities,
        if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
        'timezone_offset_minutes': ?timezoneOffsetMinutes,
      },
    );
    return DailyClosureSummaryModel.fromJson(_decode(res));
  }

  Future<Map<String, dynamic>> createRecurringReminder({
    required String userId,
    required String title,
    required String freq,
    List<String>? days,
    required String timeHhmm,
    String? notes,
    int? timezoneOffsetMinutes,
    String? clientRequestId,
  }) async {
    final res = await _post(
      '/reminders/recurring',
      body: {
        'user_id': userId,
        'title': title,
        'freq': freq,
        'days': ?days,
        'time_hhmm': timeHhmm,
        'notes': ?notes,
        'timezone_offset_minutes': ?timezoneOffsetMinutes,
        'client_request_id': ?clientRequestId,
      },
    );
    return _decode(res);
  }

  Future<Map<String, dynamic>> manageRecurringSeries({
    required String reminderId,
    required String scope, // this_only | all_future
    bool? paused,
    String? title,
    String? dueAtIso,
    String? notes,
    String? freq,
    List<String>? days,
    String? timeHhmm,
  }) async {
    final res = await _patch(
      '/reminders/$reminderId/series',
      body: {
        'scope': scope,
        'paused': ?paused,
        'title': ?title,
        'due_at': ?dueAtIso,
        'notes': ?notes,
        'freq': ?freq,
        'days': ?days,
        'time_hhmm': ?timeHhmm,
      },
    );
    return _decode(res);
  }

  Future<List<AzkarItemModel>> tapDailyZekr({
    required String userId,
    required String planDate,
    required String zekrKey,
    int increment = 1,
    bool reset = false,
  }) async {
    final res = await _post(
      '/users/$userId/daily-plan/azkar/tap',
      body: {
        'plan_date': planDate,
        'zekr_key': zekrKey,
        'increment': increment,
        'reset': reset,
      },
    );
    final data = _decode(res);
    return ((data['azkar'] as List<dynamic>?) ?? const [])
        .map((e) => AzkarItemModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  // --- Prayer Times & Automatic Notifications ---
  Future<PrayerScheduleModel> getPrayerTimes(String userId) async {
    final res = await _get('/users/$userId/prayer-times');
    return PrayerScheduleModel.fromJson(_decode(res));
  }

  Future<PrayerScheduleModel> savePrayerSettings({
    required String userId,
    required String cityName,
    required double latitude,
    required double longitude,
    required String method,
    required bool notifyEnabled,
    required int leadMinutes,
    required List<String> enabledPrayers,
    int? timezoneOffsetMinutes,
  }) async {
    final res = await _put(
      '/users/$userId/prayer-settings',
      body: {
        'city_name': cityName,
        'latitude': latitude,
        'longitude': longitude,
        'method': method,
        'notify_enabled': notifyEnabled,
        'lead_minutes': leadMinutes,
        'enabled_prayers': enabledPrayers,
        'timezone_offset_minutes': ?timezoneOffsetMinutes,
      },
    );
    return PrayerScheduleModel.fromJson(_decode(res));
  }

  // --- Stage 1: Help Me Start, Focus Sessions & Preferences ---
  Future<StartSuggestionModel> helpStart({
    required String userId,
    String? taskTitle,
    String sourceType = 'chat',
    String? sourceId,
    String? currentStep,
    bool shrink = false,
    bool changeTask = false,
  }) async {
    final res = await _post(
      '/users/$userId/help-start',
      body: {
        'user_id': userId,
        'task_title': ?taskTitle,
        'source_type': sourceType,
        'source_id': ?sourceId,
        'current_step': ?currentStep,
        'shrink': shrink,
        'change_task': changeTask,
        'client_timezone_iso': formatLocalIsoWithOffset(DateTime.now()),
      },
    );
    return StartSuggestionModel.fromJson(_decode(res));
  }

  Future<FocusSessionModel?> getActiveFocusSession(String userId) async {
    final res = await _get('/users/$userId/focus-sessions/active');
    final data = _decode(res);
    if (data['session'] == null) return null;
    return FocusSessionModel.fromJson(
      Map<String, dynamic>.from(data['session'] as Map),
    );
  }

  Future<List<FocusSessionModel>> listFocusSessions(String userId) async {
    final res = await _get('/users/$userId/focus-sessions');
    final data = _decode(res);
    return ((data['sessions'] as List<dynamic>?) ?? const [])
        .map((e) => FocusSessionModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<FocusSessionModel> startFocusSession({
    required String userId,
    required String taskTitle,
    String sourceType = 'chat',
    String? sourceId,
    String? stepText,
    int durationMinutes = 5,
  }) async {
    final res = await _post(
      '/focus-sessions',
      body: {
        'user_id': userId,
        'task_title': taskTitle,
        'source_type': sourceType,
        'source_id': ?sourceId,
        'step_text': ?stepText,
        'duration_minutes': durationMinutes,
      },
    );
    final data = _decode(res);
    return FocusSessionModel.fromJson(
      Map<String, dynamic>.from(data['session'] as Map),
    );
  }

  Future<FocusSessionModel> updateFocusSession({
    required String sessionId,
    required String
        action, // pause | resume | finish | save_checkpoint | dismiss_resume | restart
    String? outcome,
    String? whereLeftOff,
    int? durationMinutes,
    String? stepText,
  }) async {
    final res = await _patch(
      '/focus-sessions/$sessionId',
      body: {
        'action': action,
        'outcome': ?outcome,
        'where_left_off': ?whereLeftOff,
        'duration_minutes': ?durationMinutes,
        'step_text': ?stepText,
      },
    );
    final data = _decode(res);
    return FocusSessionModel.fromJson(
      Map<String, dynamic>.from(data['session'] as Map),
    );
  }

  Future<UserProfile> updateUserPreferences(
    String userId, {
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
  }) async {
    final res = await _patch(
      '/users/$userId/preferences',
      body: {
        'user_gender': ?userGender,
        'voice_gender': ?voiceGender,
        'response_length_pref': ?responseLengthPref,
        'allow_nicknames': ?allowNicknames,
        'preferred_focus_windows': ?preferredFocusWindows,
        if (clearFocusWindows) 'clear_focus_windows': true,
        'proactive_followup_enabled': ?proactiveFollowupEnabled,
        'followup_daily_limit': ?followupDailyLimit,
        'quiet_hours_start': ?quietHoursStart,
        'quiet_hours_end': ?quietHoursEnd,
        if (clearQuietHours) 'clear_quiet_hours': true,
        'work_days': ?workDays,
        if (clearWorkDays) 'clear_work_days': true,
        'weekly_review_enabled': ?weeklyReviewEnabled,
      },
    );
    final data = _decode(res);
    return UserProfile.fromJson(Map<String, dynamic>.from(data['user'] as Map));
  }

  Future<void> logFunnelEvent({
    required String eventName,
    String? placement,
    String? visitorId,
    int? timeToClickMs,
    String? path,
  }) async {
    try {
      await _post(
        '/analytics/event',
        body: {
          'event_name': eventName,
          'placement': ?placement,
          'visitor_id': ?visitorId,
          'time_to_click_ms': ?timeToClickMs,
          'path': ?path,
        },
        timeout: const Duration(seconds: 4),
      );
    } catch (_) {
      // Never block user flows if telemetry fails or runs offline.
    }
  }
}
