import 'dart:convert';
import 'package:http/http.dart' as http;

import '../models/models.dart';

class ApiException implements Exception {
  final int statusCode;
  final String message;

  ApiException(this.statusCode, this.message);

  @override
  String toString() => 'ApiException($statusCode): $message';
}

class ChatTurnResult {
  final String reply;
  final bool isIncognito;
  final CrisisSupportCard? crisisSupport;
  final List<ReminderModel> createdReminders;
  final List<MemoryModel> savedMemories;
  final Map<String, dynamic> personaTraits;
  final int retrievedMemoryCount;
  final List<Map<String, dynamic>> emailNotifications;

  const ChatTurnResult({
    required this.reply,
    required this.isIncognito,
    this.crisisSupport,
    required this.createdReminders,
    required this.savedMemories,
    required this.personaTraits,
    required this.retrievedMemoryCount,
    this.emailNotifications = const [],
  });

  factory ChatTurnResult.fromJson(Map<String, dynamic> json) {
    return ChatTurnResult(
      reply: (json['reply'] as String?) ?? '',
      isIncognito: (json['is_incognito'] as bool?) ?? false,
      crisisSupport: json['crisis_support'] != null
          ? CrisisSupportCard.fromJson(
              Map<String, dynamic>.from(json['crisis_support'] as Map),
            )
          : null,
      createdReminders: ((json['created_reminders'] as List<dynamic>?) ?? const [])
          .map((e) => ReminderModel.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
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

class VirtualMumApiClient {
  String baseUrl;
  final http.Client _client;

  VirtualMumApiClient({
    required this.baseUrl,
    http.Client? client,
  }) : _client = client ?? http.Client();

  Uri _uri(String path, [Map<String, String>? query]) {
    final normalized = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    return Uri.parse('$normalized$path').replace(queryParameters: query);
  }

  Map<String, dynamic> _decode(http.Response res) {
    final bodyText = utf8.decode(res.bodyBytes);
    final decoded = bodyText.isEmpty ? <String, dynamic>{} : jsonDecode(bodyText);
    if (res.statusCode >= 400) {
      final detail = decoded is Map && decoded['detail'] != null
          ? decoded['detail'].toString()
          : 'Request failed (${res.statusCode})';
      throw ApiException(res.statusCode, detail);
    }
    return Map<String, dynamic>.from(decoded as Map);
  }

  Future<Map<String, dynamic>> health() async {
    final res = await _client.get(_uri('/health'));
    return _decode(res);
  }

  Future<Map<String, dynamic>> getAuthConfig() async {
    final res = await _client.get(_uri('/auth/config'));
    return _decode(res);
  }

  Uri buildGoogleLoginUri({
    String? linkUserId,
    String locale = 'ar_eg',
    String baselineRole = 'warm_companion',
    String? redirectOrigin,
  }) {
    final params = <String, String>{
      'locale': locale,
      'baseline_role': baselineRole,
    };
    if (linkUserId != null && linkUserId.isNotEmpty) {
      params['link_user_id'] = linkUserId;
    }
    if (redirectOrigin != null && redirectOrigin.isNotEmpty) {
      params['redirect_origin'] = redirectOrigin;
    }
    return _uri('/auth/google/login', params);
  }

  Future<UserProfile> exchangeGoogleToken(String token) async {
    final res = await _client.post(
      _uri('/auth/google/exchange'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'token': token}),
    );
    final data = _decode(res);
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
  }) async {
    final res = await _client.post(
      _uri('/users'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'display_name': displayName,
        'locale': locale,
        'baseline_role': baselineRole,
        'radar_opt_in': radarOptIn,
        'location_consent': locationConsent,
        'age_verified_18': ageVerified18,
        if (email != null && email.isNotEmpty) 'email': email,
        if (notificationEmail != null && notificationEmail.isNotEmpty)
          'notification_email': notificationEmail,
        'email_notifications': emailNotifications,
      }),
    );
    final data = _decode(res);
    return UserProfile.fromJson(Map<String, dynamic>.from(data['user'] as Map));
  }

  Future<UserProfile> updateEmailSettings(
    String userId, {
    String? notificationEmail,
    bool? emailNotifications,
  }) async {
    final res = await _client.patch(
      _uri('/users/$userId/email-settings'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'notification_email': ?notificationEmail,
        'email_notifications': ?emailNotifications,
      }),
    );
    final data = _decode(res);
    return UserProfile.fromJson(Map<String, dynamic>.from(data['user'] as Map));
  }

  Future<Map<String, dynamic>> sendTestEmail(String userId) async {
    final res = await _client.post(_uri('/users/$userId/email-test'));
    return _decode(res);
  }

  Future<UserProfile> getUser(String userId) async {
    final res = await _client.get(_uri('/users/$userId'));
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
  }) async {
    final res = await _client.patch(
      _uri('/users/$userId/consent'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'radar_opt_in': ?radarOptIn,
        'incognito_default': ?incognitoDefault,
        'location_consent': ?locationConsent,
        'age_verified_18': ?ageVerified18,
        'radar_night_hide': ?radarNightHide,
      }),
    );
    final data = _decode(res);
    return UserProfile.fromJson(Map<String, dynamic>.from(data['user'] as Map));
  }

  Future<List<ChatMessageModel>> getMessages(String userId) async {
    final res = await _client.get(_uri('/users/$userId/messages'));
    final data = _decode(res);
    return ((data['messages'] as List<dynamic>?) ?? const [])
        .map((e) => ChatMessageModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<ChatTurnResult> sendChat({
    required String userId,
    required String message,
    bool? isIncognito,
    String? imageBase64,
    String? imageMimeType,
    String? audioBase64,
    String? audioMimeType,
  }) async {
    final res = await _client.post(
      _uri('/chat'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'user_id': userId,
        'message': message,
        'is_incognito': ?isIncognito,
        'image_base64': ?imageBase64,
        'image_mime_type': ?imageMimeType,
        'audio_base64': ?audioBase64,
        'audio_mime_type': ?audioMimeType,
        'client_timezone_iso': DateTime.now().toIso8601String(),
      }),
    );
    return ChatTurnResult.fromJson(_decode(res));
  }

  Future<List<ReminderModel>> getReminders(String userId) async {
    final res = await _client.get(_uri('/users/$userId/reminders'));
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
  }) async {
    final res = await _client.post(
      _uri('/reminders'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'user_id': userId,
        'title': title,
        'due_at': dueAtIso,
        'notes': ?notes,
      }),
    );
    return _decode(res);
  }

  Future<ReminderModel> createReminder({
    required String userId,
    required String title,
    required String dueAtIso,
    String? notes,
  }) async {
    final data = await createReminderWithStatus(
      userId: userId,
      title: title,
      dueAtIso: dueAtIso,
      notes: notes,
    );
    return ReminderModel.fromJson(Map<String, dynamic>.from(data['reminder'] as Map));
  }

  Future<Map<String, dynamic>> sendReminderEmail(String reminderId) async {
    final res = await _client.post(_uri('/reminders/$reminderId/send-email'));
    return _decode(res);
  }

  Future<Map<String, dynamic>> reminderAction({
    required String reminderId,
    required String action,
    int snoozeMinutes = 15,
  }) async {
    final res = await _client.post(
      _uri('/reminders/$reminderId/action'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'action': action,
        'snooze_minutes': snoozeMinutes,
      }),
    );
    return _decode(res);
  }

  Future<PersonaProfile> getPersona(String userId) async {
    final res = await _client.get(_uri('/users/$userId/persona'));
    return PersonaProfile.fromJson(_decode(res));
  }

  Future<PersonaProfile> resetPersona(String userId) async {
    final res = await _client.post(_uri('/users/$userId/persona/reset'));
    return PersonaProfile.fromJson(_decode(res));
  }

  Future<UserProfile> updateBaselineRole(
    String userId,
    String baselineRole,
  ) async {
    final res = await _client.patch(
      _uri('/users/$userId/persona/baseline'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'baseline_role': baselineRole}),
    );
    final data = _decode(res);
    return UserProfile.fromJson(Map<String, dynamic>.from(data['user'] as Map));
  }

  Future<List<MemoryModel>> getMemories(String userId) async {
    final res = await _client.get(_uri('/users/$userId/memories'));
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
    final res = await _client.post(
      _uri('/memories'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'user_id': userId,
        'category': category,
        'content': content,
        'importance': importance,
        'user_verified': true,
      }),
    );
    final data = _decode(res);
    return MemoryModel.fromJson(Map<String, dynamic>.from(data['memory'] as Map));
  }

  Future<MemoryModel> updateMemory(String memoryId, String content) async {
    final res = await _client.patch(
      _uri('/memories/$memoryId'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'content': content, 'user_verified': true}),
    );
    final data = _decode(res);
    return MemoryModel.fromJson(Map<String, dynamic>.from(data['memory'] as Map));
  }

  Future<void> deleteMemory(String memoryId) async {
    final res = await _client.delete(_uri('/memories/$memoryId'));
    _decode(res);
  }

  Future<List<EmergencyContactModel>> getEmergencyContacts(String userId) async {
    final res = await _client.get(_uri('/users/$userId/emergency-contacts'));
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
    final res = await _client.post(
      _uri('/emergency-contacts'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'user_id': userId,
        'contact_name': contactName,
        'phone_number': phoneNumber,
        'relation': ?relation,
      }),
    );
    final data = _decode(res);
    return EmergencyContactModel.fromJson(
      Map<String, dynamic>.from(data['contact'] as Map),
    );
  }

  Future<void> deleteEmergencyContact(String contactId) async {
    final res = await _client.delete(_uri('/emergency-contacts/$contactId'));
    _decode(res);
  }

  Future<Map<String, dynamic>> triggerSos({
    required String userId,
    required double latitude,
    required double longitude,
    required bool locationConsentConfirmed,
    String? customMessage,
  }) async {
    final res = await _client.post(
      _uri('/sos/trigger'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'user_id': userId,
        'latitude': latitude,
        'longitude': longitude,
        'location_consent_confirmed': locationConsentConfirmed,
        'custom_message': ?customMessage,
      }),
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
    final res = await _client.post(
      _uri('/radar/presence'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'user_id': userId,
        'latitude': latitude,
        'longitude': longitude,
        'current_goal': ?currentGoal,
        'is_visible': isVisible,
      }),
    );
    return _decode(res);
  }

  Future<List<NearbyUserModel>> discoverNearby({
    required String userId,
    required double latitude,
    required double longitude,
  }) async {
    final res = await _client.get(
      _uri('/radar/nearby', {
        'user_id': userId,
        'latitude': latitude.toString(),
        'longitude': longitude.toString(),
      }),
    );
    final data = _decode(res);
    return ((data['nearby_users'] as List<dynamic>?) ?? const [])
        .map((e) => NearbyUserModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<void> sendFriendRequest({
    required String requesterId,
    required String addresseeId,
  }) async {
    final res = await _client.post(
      _uri('/friends/request'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'requester_id': requesterId,
        'addressee_id': addresseeId,
      }),
    );
    _decode(res);
  }

  Future<List<FriendshipModel>> listFriends(String userId) async {
    final res = await _client.get(_uri('/users/$userId/friends'));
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
    final res = await _client.post(
      _uri('/friends/$friendshipId/respond'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'user_id': userId, 'decision': decision}),
    );
    _decode(res);
  }

  Future<void> updateLocationSharing({
    required String friendshipId,
    required String userId,
    required bool shareExactLocation,
    int durationMinutes = 30,
  }) async {
    final res = await _client.patch(
      _uri('/friends/$friendshipId/location-sharing'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'user_id': userId,
        'share_exact_location': shareExactLocation,
        'duration_minutes': durationMinutes,
      }),
    );
    _decode(res);
  }

  Future<SharedGoalModel> createGoal({
    required String userId,
    required String title,
    String category = 'study',
  }) async {
    final res = await _client.post(
      _uri('/goals'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'user_id': userId,
        'title': title,
        'category': category,
      }),
    );
    final data = _decode(res);
    return SharedGoalModel.fromJson(Map<String, dynamic>.from(data['goal'] as Map));
  }

  Future<List<SharedGoalModel>> listGoals(String userId) async {
    final res = await _client.get(_uri('/users/$userId/goals'));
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
    final res = await _client.post(
      _uri('/radar/block'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'user_id': userId, 'target_user_id': targetUserId}),
    );
    _decode(res);
  }

  Future<void> unblockRadarUser({
    required String userId,
    required String targetUserId,
  }) async {
    final res = await _client.delete(
      _uri('/radar/block/$targetUserId', {'user_id': userId}),
    );
    _decode(res);
  }

  Future<List<BlockedUserModel>> listBlockedUsers(String userId) async {
    final res = await _client.get(_uri('/users/$userId/blocks'));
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
    final res = await _client.post(
      _uri('/radar/report'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'reporter_id': reporterId,
        'target_user_id': targetUserId,
        'reason': reason,
        'details': ?details,
        'also_block': alsoBlock,
      }),
    );
    _decode(res);
  }

  // --- Web Push & Due Scheduler ---
  Future<String> getVapidPublicKey() async {
    final res = await _client.get(_uri('/push/vapid-public-key'));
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
    final res = await _client.post(
      _uri('/push/subscribe'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'user_id': userId,
        'endpoint': endpoint,
        'p256dh': p256dh,
        'auth': auth,
        'user_agent': ?userAgent,
      }),
    );
    _decode(res);
  }

  Future<Map<String, dynamic>> sendTestPush(String userId) async {
    final res = await _client.post(_uri('/users/$userId/push-test'));
    return _decode(res);
  }

  Future<Map<String, dynamic>> dispatchDueReminders() async {
    final res = await _client.post(_uri('/cron/dispatch-due'));
    return _decode(res);
  }

  // --- Daily Brief, Mood Journal, Weekly Insights & Habits ---
  Future<DailyBriefModel> getDailyBrief(String userId) async {
    final res = await _client.get(_uri('/users/$userId/daily-brief'));
    return DailyBriefModel.fromJson(_decode(res));
  }

  Future<MoodLogModel> createMoodLog({
    required String userId,
    required String mood,
    int energy = 3,
    String? note,
  }) async {
    final res = await _client.post(
      _uri('/moods'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'user_id': userId,
        'mood': mood,
        'energy': energy,
        'note': ?note,
      }),
    );
    final data = _decode(res);
    return MoodLogModel.fromJson(Map<String, dynamic>.from(data['mood'] as Map));
  }

  Future<List<MoodLogModel>> listMoodLogs(String userId) async {
    final res = await _client.get(_uri('/users/$userId/moods'));
    final data = _decode(res);
    return ((data['moods'] as List<dynamic>?) ?? const [])
        .map((e) => MoodLogModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<WeeklyInsightsModel> getWeeklyInsights(String userId) async {
    final res = await _client.get(_uri('/users/$userId/insights/weekly'));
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
    final res = await _client.post(
      _uri('/habits'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'user_id': userId, 'title': title, 'frequency': frequency}),
    );
    final data = _decode(res);
    return HabitModel.fromJson(Map<String, dynamic>.from(data['habit'] as Map));
  }

  Future<List<HabitModel>> listHabits(String userId) async {
    final res = await _client.get(_uri('/users/$userId/habits'));
    final data = _decode(res);
    return ((data['habits'] as List<dynamic>?) ?? const [])
        .map((e) => HabitModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<HabitModel> checkinHabit(String habitId, {String? localDate}) async {
    final res = await _client.post(
      _uri('/habits/$habitId/checkin'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'local_date': ?localDate}),
    );
    final data = _decode(res);
    return HabitModel.fromJson(Map<String, dynamic>.from(data['habit'] as Map));
  }

  Future<void> deleteHabit(String habitId) async {
    final res = await _client.delete(_uri('/habits/$habitId'));
    _decode(res);
  }

  // --- Privacy Export/Delete & Admin Analytics ---
  Future<String> exportUserDataRaw(String userId) async {
    final res = await _client.get(_uri('/users/$userId/export'));
    if (res.statusCode >= 400) {
      throw ApiException(res.statusCode, 'تعذر تصدير البيانات');
    }
    return utf8.decode(res.bodyBytes);
  }

  Future<void> deleteUserAccount(String userId) async {
    final res = await _client.delete(_uri('/users/$userId'));
    _decode(res);
  }

  Future<Map<String, dynamic>> getAdminAnalytics() async {
    final res = await _client.get(_uri('/admin/analytics'));
    final data = _decode(res);
    return Map<String, dynamic>.from((data['analytics'] as Map?) ?? const {});
  }
}
