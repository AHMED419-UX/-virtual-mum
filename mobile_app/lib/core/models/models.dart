import 'dart:typed_data';

class UserProfile {
  final String id;
  final String displayName;
  final String locale;
  final String baselineRole;
  final bool radarOptIn;
  final bool incognitoDefault;
  final bool locationConsent;
  final String? email;
  final bool googleLinked;
  final String? avatarUrl;
  final String? notificationEmail;
  final bool emailNotifications;
  final bool ageVerified18;
  final bool radarNightHide;
  final int timezoneOffsetMinutes;
  final String userGender;
  final int? age;
  final String voiceGender;
  final bool guardianConsent;
  final String? termsAcceptedAt;

  const UserProfile({
    required this.id,
    required this.displayName,
    required this.locale,
    required this.baselineRole,
    required this.radarOptIn,
    required this.incognitoDefault,
    required this.locationConsent,
    this.email,
    this.googleLinked = false,
    this.avatarUrl,
    this.notificationEmail,
    this.emailNotifications = false,
    this.ageVerified18 = false,
    this.radarNightHide = true,
    this.timezoneOffsetMinutes = 120,
    this.userGender = 'unspecified',
    this.age,
    this.voiceGender = 'female',
    this.guardianConsent = false,
    this.termsAcceptedAt,
  });

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    return UserProfile(
      id: json['id'] as String,
      displayName: json['display_name'] as String,
      locale: (json['locale'] as String?) ?? 'ar_eg',
      baselineRole: (json['baseline_role'] as String?) ?? 'warm_companion',
      radarOptIn: (json['radar_opt_in'] as bool?) ?? false,
      incognitoDefault: (json['incognito_default'] as bool?) ?? false,
      locationConsent: (json['location_consent'] as bool?) ?? false,
      email: json['email'] as String?,
      googleLinked: (json['google_linked'] as bool?) ?? false,
      avatarUrl: json['avatar_url'] as String?,
      notificationEmail: json['notification_email'] as String?,
      emailNotifications: (json['email_notifications'] as bool?) ?? false,
      ageVerified18: (json['age_verified_18'] as bool?) ?? false,
      radarNightHide: (json['radar_night_hide'] as bool?) ?? true,
      timezoneOffsetMinutes: (json['timezone_offset_minutes'] as int?) ?? 120,
      userGender: (json['user_gender'] as String?) ?? 'unspecified',
      age: (json['age'] as num?)?.toInt(),
      voiceGender: (json['voice_gender'] as String?) ?? 'female',
      guardianConsent: (json['guardian_consent'] as bool?) ?? false,
      termsAcceptedAt: json['terms_accepted_at'] as String?,
    );
  }

  UserProfile copyWith({
    String? baselineRole,
    bool? radarOptIn,
    bool? incognitoDefault,
    bool? locationConsent,
    bool? ageVerified18,
    bool? radarNightHide,
    String? userGender,
    int? age,
    String? voiceGender,
    bool? guardianConsent,
    String? termsAcceptedAt,
  }) {
    return UserProfile(
      id: id,
      displayName: displayName,
      locale: locale,
      baselineRole: baselineRole ?? this.baselineRole,
      radarOptIn: radarOptIn ?? this.radarOptIn,
      incognitoDefault: incognitoDefault ?? this.incognitoDefault,
      locationConsent: locationConsent ?? this.locationConsent,
      email: email,
      googleLinked: googleLinked,
      avatarUrl: avatarUrl,
      notificationEmail: notificationEmail,
      emailNotifications: emailNotifications,
      ageVerified18: ageVerified18 ?? this.ageVerified18,
      radarNightHide: radarNightHide ?? this.radarNightHide,
      timezoneOffsetMinutes: timezoneOffsetMinutes,
      userGender: userGender ?? this.userGender,
      age: age ?? this.age,
      voiceGender: voiceGender ?? this.voiceGender,
      guardianConsent: guardianConsent ?? this.guardianConsent,
      termsAcceptedAt: termsAcceptedAt ?? this.termsAcceptedAt,
    );
  }
}

class PersonaProfile {
  final String userId;
  final String baselineRole;
  final Map<String, dynamic> traits;
  final int interactionCount;
  final String updatedAt;

  const PersonaProfile({
    required this.userId,
    required this.baselineRole,
    required this.traits,
    required this.interactionCount,
    required this.updatedAt,
  });

  factory PersonaProfile.fromJson(Map<String, dynamic> json) {
    return PersonaProfile(
      userId: json['user_id'] as String,
      baselineRole: (json['baseline_role'] as String?) ?? 'warm_companion',
      traits: Map<String, dynamic>.from(
        (json['traits'] as Map<dynamic, dynamic>?) ?? const {},
      ),
      interactionCount: (json['interaction_count'] as int?) ?? 0,
      updatedAt: (json['updated_at'] as String?) ?? '',
    );
  }
}

class CrisisSupportCard {
  final String title;
  final String message;
  final List<Map<String, dynamic>> actions;

  const CrisisSupportCard({
    required this.title,
    required this.message,
    required this.actions,
  });

  factory CrisisSupportCard.fromJson(Map<String, dynamic> json) {
    return CrisisSupportCard(
      title: (json['title'] as String?) ?? '',
      message: (json['message'] as String?) ?? '',
      actions: ((json['actions'] as List<dynamic>?) ?? const [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList(),
    );
  }
}

class ChatMessageModel {
  final String id;
  final String role;
  final String content;
  final String? mediaType;
  final bool isIncognito;
  final String createdAt;
  final CrisisSupportCard? crisisSupport;
  final Uint8List? localImageBytes;
  final List<ReminderModel> createdReminders;

  const ChatMessageModel({
    required this.id,
    required this.role,
    required this.content,
    this.mediaType,
    required this.isIncognito,
    required this.createdAt,
    this.crisisSupport,
    this.localImageBytes,
    this.createdReminders = const [],
  });

  factory ChatMessageModel.fromJson(Map<String, dynamic> json) {
    return ChatMessageModel(
      id: (json['id'] as String?) ?? '',
      role: (json['role'] as String?) ?? 'assistant',
      content: (json['content'] as String?) ?? '',
      mediaType: json['media_type'] as String?,
      isIncognito: (json['is_incognito'] as bool?) ?? false,
      createdAt: (json['created_at'] as String?) ?? '',
    );
  }
}

class ReminderModel {
  final String id;
  final String title;
  final String? notes;
  final String dueAt;
  final String status;
  final int snoozeCount;
  final int passCount;
  final String? emailSentAt;

  const ReminderModel({
    required this.id,
    required this.title,
    this.notes,
    required this.dueAt,
    required this.status,
    required this.snoozeCount,
    required this.passCount,
    this.emailSentAt,
  });

  factory ReminderModel.fromJson(Map<String, dynamic> json) {
    return ReminderModel(
      id: json['id'] as String,
      title: json['title'] as String,
      notes: json['notes'] as String?,
      dueAt: json['due_at'] as String,
      status: (json['status'] as String?) ?? 'pending',
      snoozeCount: (json['snooze_count'] as int?) ?? 0,
      passCount: (json['pass_count'] as int?) ?? 0,
      emailSentAt: json['email_sent_at'] as String?,
    );
  }
}

class MemoryModel {
  final String id;
  final String category;
  final String content;
  final int importance;
  final bool userVerified;
  final String createdAt;

  const MemoryModel({
    required this.id,
    required this.category,
    required this.content,
    required this.importance,
    required this.userVerified,
    required this.createdAt,
  });

  factory MemoryModel.fromJson(Map<String, dynamic> json) {
    return MemoryModel(
      id: json['id'] as String,
      category: (json['category'] as String?) ?? 'general',
      content: json['content'] as String,
      importance: (json['importance'] as int?) ?? 3,
      userVerified: (json['user_verified'] as bool?) ?? false,
      createdAt: (json['created_at'] as String?) ?? '',
    );
  }
}

class EmergencyContactModel {
  final String id;
  final String contactName;
  final String phoneNumber;
  final String? relation;
  final int priority;

  const EmergencyContactModel({
    required this.id,
    required this.contactName,
    required this.phoneNumber,
    this.relation,
    required this.priority,
  });

  factory EmergencyContactModel.fromJson(Map<String, dynamic> json) {
    return EmergencyContactModel(
      id: json['id'] as String,
      contactName: json['contact_name'] as String,
      phoneNumber: json['phone_number'] as String,
      relation: json['relation'] as String?,
      priority: (json['priority'] as int?) ?? 1,
    );
  }
}

class NearbyUserModel {
  final String userId;
  final String displayName;
  final String distanceLabel;
  final String? currentGoal;
  final String friendshipStatus;
  final String? friendshipId;
  final Map<String, dynamic>? exactLocation;

  const NearbyUserModel({
    required this.userId,
    required this.displayName,
    required this.distanceLabel,
    this.currentGoal,
    required this.friendshipStatus,
    this.friendshipId,
    this.exactLocation,
  });

  factory NearbyUserModel.fromJson(Map<String, dynamic> json) {
    return NearbyUserModel(
      userId: json['user_id'] as String,
      displayName: json['display_name'] as String,
      distanceLabel: (json['distance_label'] as String?) ?? '~?',
      currentGoal: json['current_goal'] as String?,
      friendshipStatus: (json['friendship_status'] as String?) ?? 'none',
      friendshipId: json['friendship_id'] as String?,
      exactLocation: json['exact_location'] != null
          ? Map<String, dynamic>.from(json['exact_location'] as Map)
          : null,
    );
  }
}

class FriendshipModel {
  final String id;
  final String requesterId;
  final String addresseeId;
  final String requesterName;
  final String addresseeName;
  final String status;
  final bool shareExactLocation;
  final String? locationExpiresAt;

  const FriendshipModel({
    required this.id,
    required this.requesterId,
    required this.addresseeId,
    required this.requesterName,
    required this.addresseeName,
    required this.status,
    required this.shareExactLocation,
    this.locationExpiresAt,
  });

  factory FriendshipModel.fromJson(Map<String, dynamic> json) {
    return FriendshipModel(
      id: json['id'] as String,
      requesterId: json['requester_id'] as String,
      addresseeId: json['addressee_id'] as String,
      requesterName: (json['requester_name'] as String?) ?? '',
      addresseeName: (json['addressee_name'] as String?) ?? '',
      status: (json['status'] as String?) ?? 'pending',
      shareExactLocation: (json['share_exact_location'] as bool?) ?? false,
      locationExpiresAt: json['location_expires_at'] as String?,
    );
  }
}

class SharedGoalModel {
  final String id;
  final String title;
  final String category;
  final bool completed;

  const SharedGoalModel({
    required this.id,
    required this.title,
    required this.category,
    required this.completed,
  });

  factory SharedGoalModel.fromJson(Map<String, dynamic> json) {
    return SharedGoalModel(
      id: json['id'] as String,
      title: json['title'] as String,
      category: (json['category'] as String?) ?? 'study',
      completed: (json['completed'] as bool?) ?? false,
    );
  }
}

class BlockedUserModel {
  final String blockedId;
  final String displayName;
  final String createdAt;

  const BlockedUserModel({
    required this.blockedId,
    required this.displayName,
    required this.createdAt,
  });

  factory BlockedUserModel.fromJson(Map<String, dynamic> json) {
    return BlockedUserModel(
      blockedId: (json['blocked_id'] as String?) ?? '',
      displayName: (json['display_name'] as String?) ?? 'مستخدم',
      createdAt: (json['created_at'] as String?) ?? '',
    );
  }
}

class MoodLogModel {
  final String id;
  final String mood;
  final int energy;
  final String? note;
  final String createdAt;

  const MoodLogModel({
    required this.id,
    required this.mood,
    required this.energy,
    this.note,
    required this.createdAt,
  });

  factory MoodLogModel.fromJson(Map<String, dynamic> json) {
    return MoodLogModel(
      id: (json['id'] as String?) ?? '',
      mood: (json['mood'] as String?) ?? 'calm',
      energy: (json['energy'] as int?) ?? 3,
      note: json['note'] as String?,
      createdAt: (json['created_at'] as String?) ?? '',
    );
  }
}

class HabitModel {
  final String id;
  final String title;
  final String frequency;
  final int currentStreak;
  final int bestStreak;
  final String? lastCheckinDate;

  const HabitModel({
    required this.id,
    required this.title,
    required this.frequency,
    required this.currentStreak,
    required this.bestStreak,
    this.lastCheckinDate,
  });

  factory HabitModel.fromJson(Map<String, dynamic> json) {
    return HabitModel(
      id: (json['id'] as String?) ?? '',
      title: (json['title'] as String?) ?? '',
      frequency: (json['frequency'] as String?) ?? 'daily',
      currentStreak: (json['current_streak'] as int?) ?? 0,
      bestStreak: (json['best_streak'] as int?) ?? 0,
      lastCheckinDate: json['last_checkin_date'] as String?,
    );
  }
}

class HabitCheckinResult {
  final HabitModel habit;
  final String? milestoneMessage;

  const HabitCheckinResult({
    required this.habit,
    this.milestoneMessage,
  });
}

class DailyBriefModel {
  final String period;
  final String headline;
  final String message;
  final String checkinQuestion;
  final int pendingRemindersCount;
  final int habitsCount;
  final int topStreak;
  final String? streakMilestone;

  const DailyBriefModel({
    required this.period,
    required this.headline,
    required this.message,
    required this.checkinQuestion,
    required this.pendingRemindersCount,
    required this.habitsCount,
    required this.topStreak,
    this.streakMilestone,
  });

  factory DailyBriefModel.fromJson(Map<String, dynamic> json) {
    return DailyBriefModel(
      period: (json['period'] as String?) ?? 'morning',
      headline: (json['headline'] as String?) ?? '',
      message: (json['message'] as String?) ?? '',
      checkinQuestion: (json['checkin_question'] as String?) ?? '',
      pendingRemindersCount: (json['pending_reminders_count'] as int?) ?? 0,
      habitsCount: (json['habits_count'] as int?) ?? 0,
      topStreak: (json['top_streak'] as int?) ?? 0,
      streakMilestone: json['streak_milestone'] as String?,
    );
  }
}

class WeeklyInsightsModel {
  final int completedReminders7d;
  final int pendingRemindersTotal;
  final String? mostProductiveDay;
  final int moodCheckins7d;
  final Map<String, dynamic> moodBreakdown;
  final double? averageEnergy7d;
  final int bestHabitStreak;
  final int activeHabitsCount;

  const WeeklyInsightsModel({
    required this.completedReminders7d,
    required this.pendingRemindersTotal,
    this.mostProductiveDay,
    required this.moodCheckins7d,
    required this.moodBreakdown,
    this.averageEnergy7d,
    required this.bestHabitStreak,
    required this.activeHabitsCount,
  });

  factory WeeklyInsightsModel.fromJson(Map<String, dynamic> json) {
    return WeeklyInsightsModel(
      completedReminders7d: (json['completed_reminders_7d'] as int?) ?? 0,
      pendingRemindersTotal: (json['pending_reminders_total'] as int?) ?? 0,
      mostProductiveDay: json['most_productive_day'] as String?,
      moodCheckins7d: (json['mood_checkins_7d'] as int?) ?? 0,
      moodBreakdown: Map<String, dynamic>.from(
        (json['mood_breakdown'] as Map<dynamic, dynamic>?) ?? const {},
      ),
      averageEnergy7d: (json['average_energy_7d'] as num?)?.toDouble(),
      bestHabitStreak: (json['best_habit_streak'] as int?) ?? 0,
      activeHabitsCount: (json['active_habits_count'] as int?) ?? 0,
    );
  }
}

class DailyPlanItemModel {
  final String? id;
  final String planDate;
  final String category;
  final String details;
  final String? remindAtTime;
  final bool remindEnabled;
  final String? reminderId;
  final bool isDone;
  final int position;

  const DailyPlanItemModel({
    this.id,
    required this.planDate,
    required this.category,
    required this.details,
    this.remindAtTime,
    this.remindEnabled = true,
    this.reminderId,
    this.isDone = false,
    this.position = 0,
  });

  factory DailyPlanItemModel.fromJson(Map<String, dynamic> json) {
    return DailyPlanItemModel(
      id: json['id'] as String?,
      planDate: (json['plan_date'] as String?) ?? '',
      category: (json['category'] as String?) ?? 'مذاكرة',
      details: (json['details'] as String?) ?? '',
      remindAtTime: json['remind_at_time'] as String?,
      remindEnabled: (json['remind_enabled'] as bool?) ?? true,
      reminderId: json['reminder_id'] as String?,
      isDone: (json['is_done'] as bool?) ?? false,
      position: (json['position'] as int?) ?? 0,
    );
  }

  Map<String, dynamic> toInputJson() => {
        if (id != null && id!.isNotEmpty) 'id': id,
        'category': category,
        'details': details,
        'remind_at_time': remindAtTime,
        'remind_enabled': remindEnabled,
        'is_done': isDone,
      };
}

class AzkarItemModel {
  final String key;
  final String title;
  final String subtitle;
  final int count;
  final int target;
  final bool isCompleted;

  const AzkarItemModel({
    required this.key,
    required this.title,
    required this.subtitle,
    required this.count,
    required this.target,
    required this.isCompleted,
  });

  factory AzkarItemModel.fromJson(Map<String, dynamic> json) {
    return AzkarItemModel(
      key: (json['key'] as String?) ?? '',
      title: (json['title'] as String?) ?? '',
      subtitle: (json['subtitle'] as String?) ?? '',
      count: (json['count'] as int?) ?? 0,
      target: (json['target'] as int?) ?? 33,
      isCompleted: (json['is_completed'] as bool?) ?? false,
    );
  }
}

class DailyPlanDayModel {
  final String planDate;
  final List<DailyPlanItemModel> items;
  final List<AzkarItemModel> azkar;
  final List<ReminderModel> syncedReminders;

  const DailyPlanDayModel({
    required this.planDate,
    required this.items,
    required this.azkar,
    this.syncedReminders = const [],
  });

  factory DailyPlanDayModel.fromJson(Map<String, dynamic> json) {
    return DailyPlanDayModel(
      planDate: (json['plan_date'] as String?) ?? '',
      items: ((json['items'] as List<dynamic>?) ?? const [])
          .map((e) => DailyPlanItemModel.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      azkar: ((json['azkar'] as List<dynamic>?) ?? const [])
          .map((e) => AzkarItemModel.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      syncedReminders: ((json['synced_reminders'] as List<dynamic>?) ?? const [])
          .map((e) => ReminderModel.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
    );
  }
}

class PrayerTimingItemModel {
  final String key;
  final String nameAr;
  final bool notifiable;
  final String time24;
  final String time12;
  final String iso;
  final bool enabledForNotify;
  final String? remainingLabel;

  const PrayerTimingItemModel({
    required this.key,
    required this.nameAr,
    required this.notifiable,
    required this.time24,
    required this.time12,
    required this.iso,
    this.enabledForNotify = true,
    this.remainingLabel,
  });

  factory PrayerTimingItemModel.fromJson(Map<String, dynamic> json) {
    return PrayerTimingItemModel(
      key: (json['key'] as String?) ?? '',
      nameAr: (json['name_ar'] as String?) ?? '',
      notifiable: (json['notifiable'] as bool?) ?? true,
      time24: (json['time_24'] as String?) ?? '',
      time12: (json['time_12'] as String?) ?? '',
      iso: (json['iso'] as String?) ?? '',
      enabledForNotify: (json['enabled_for_notify'] as bool?) ?? true,
      remainingLabel: json['remaining_label'] as String?,
    );
  }
}

class PrayerCityPresetModel {
  final String name;
  final double lat;
  final double lon;
  final int tz;
  final String method;

  const PrayerCityPresetModel({
    required this.name,
    required this.lat,
    required this.lon,
    required this.tz,
    required this.method,
  });

  factory PrayerCityPresetModel.fromJson(Map<String, dynamic> json) {
    return PrayerCityPresetModel(
      name: (json['name'] as String?) ?? 'القاهرة',
      lat: (json['lat'] as num?)?.toDouble() ?? 30.0444,
      lon: (json['lon'] as num?)?.toDouble() ?? 31.2357,
      tz: (json['tz'] as int?) ?? 120,
      method: (json['method'] as String?) ?? 'egypt',
    );
  }
}

class PrayerSettingsModel {
  final String cityName;
  final double latitude;
  final double longitude;
  final String method;
  final bool notifyEnabled;
  final int leadMinutes;
  final List<String> enabledPrayers;

  const PrayerSettingsModel({
    required this.cityName,
    required this.latitude,
    required this.longitude,
    required this.method,
    required this.notifyEnabled,
    required this.leadMinutes,
    required this.enabledPrayers,
  });

  factory PrayerSettingsModel.fromJson(Map<String, dynamic> json) {
    return PrayerSettingsModel(
      cityName: (json['city_name'] as String?) ?? 'القاهرة',
      latitude: (json['latitude'] as num?)?.toDouble() ?? 30.0444,
      longitude: (json['longitude'] as num?)?.toDouble() ?? 31.2357,
      method: (json['method'] as String?) ?? 'egypt',
      notifyEnabled: (json['notify_enabled'] as bool?) ?? false,
      leadMinutes: (json['lead_minutes'] as int?) ?? 0,
      enabledPrayers: ((json['enabled_prayers'] as List<dynamic>?) ??
              const ['fajr', 'dhuhr', 'asr', 'maghrib', 'isha'])
          .map((e) => e.toString())
          .toList(),
    );
  }
}

class PrayerScheduleModel {
  final String localDate;
  final PrayerTimingItemModel? nextPrayer;
  final List<PrayerTimingItemModel> prayers;
  final PrayerSettingsModel settings;
  final List<PrayerCityPresetModel> cities;
  final List<ReminderModel> syncedReminders;

  const PrayerScheduleModel({
    required this.localDate,
    this.nextPrayer,
    required this.prayers,
    required this.settings,
    this.cities = const [],
    this.syncedReminders = const [],
  });

  factory PrayerScheduleModel.fromJson(Map<String, dynamic> json) {
    return PrayerScheduleModel(
      localDate: (json['local_date'] as String?) ?? '',
      nextPrayer: json['next_prayer'] != null
          ? PrayerTimingItemModel.fromJson(
              Map<String, dynamic>.from(json['next_prayer'] as Map),
            )
          : null,
      prayers: ((json['prayers'] as List<dynamic>?) ?? const [])
          .map((e) => PrayerTimingItemModel.fromJson(
                Map<String, dynamic>.from(e as Map),
              ))
          .toList(),
      settings: PrayerSettingsModel.fromJson(
        Map<String, dynamic>.from((json['settings'] as Map?) ?? const {}),
      ),
      cities: ((json['cities'] as List<dynamic>?) ?? const [])
          .map((e) => PrayerCityPresetModel.fromJson(
                Map<String, dynamic>.from(e as Map),
              ))
          .toList(),
      syncedReminders: ((json['synced_reminders'] as List<dynamic>?) ?? const [])
          .map((e) => ReminderModel.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
    );
  }
}
