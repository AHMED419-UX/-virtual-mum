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
  final bool proactiveFollowupEnabled;
  final int followupDailyLimit;
  final String? quietHoursStart;
  final String? quietHoursEnd;
  final bool allowNicknames;
  final String responseLengthPref;
  final String? preferredFocusWindows;
  final List<String>? workDays;
  final bool weeklyReviewEnabled;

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
    this.proactiveFollowupEnabled = false,
    this.followupDailyLimit = 2,
    this.quietHoursStart,
    this.quietHoursEnd,
    this.allowNicknames = false,
    this.responseLengthPref = 'concise',
    this.preferredFocusWindows,
    this.workDays,
    this.weeklyReviewEnabled = true,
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
      proactiveFollowupEnabled:
          (json['proactive_followup_enabled'] as bool?) ?? false,
      followupDailyLimit: (json['followup_daily_limit'] as int?) ?? 2,
      quietHoursStart: json['quiet_hours_start'] as String?,
      quietHoursEnd: json['quiet_hours_end'] as String?,
      allowNicknames: (json['allow_nicknames'] as bool?) ?? false,
      responseLengthPref:
          (json['response_length_pref'] as String?) ?? 'concise',
      preferredFocusWindows: json['preferred_focus_windows'] as String?,
      workDays: (json['work_days'] as List<dynamic>?)
          ?.map((e) => e.toString())
          .toList(),
      weeklyReviewEnabled: (json['weekly_review_enabled'] as bool?) ?? true,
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
    bool? proactiveFollowupEnabled,
    int? followupDailyLimit,
    String? quietHoursStart,
    String? quietHoursEnd,
    bool? allowNicknames,
    String? responseLengthPref,
    String? preferredFocusWindows,
    List<String>? workDays,
    bool? weeklyReviewEnabled,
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
      proactiveFollowupEnabled:
          proactiveFollowupEnabled ?? this.proactiveFollowupEnabled,
      followupDailyLimit: followupDailyLimit ?? this.followupDailyLimit,
      quietHoursStart: quietHoursStart ?? this.quietHoursStart,
      quietHoursEnd: quietHoursEnd ?? this.quietHoursEnd,
      allowNicknames: allowNicknames ?? this.allowNicknames,
      responseLengthPref: responseLengthPref ?? this.responseLengthPref,
      preferredFocusWindows:
          preferredFocusWindows ?? this.preferredFocusWindows,
      workDays: workDays ?? this.workDays,
      weeklyReviewEnabled: weeklyReviewEnabled ?? this.weeklyReviewEnabled,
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

class StructuredActionModel {
  final String type;
  final String? task;
  final String? taskTitle;
  final String? fullTaskContext;
  final String? stepText;
  final int? duration;
  final int? suggestedMinutes;
  final int? selectedMinutes;
  final int? availableMinutes;
  final String label;
  final String status;
  final String? sourceId;

  const StructuredActionModel({
    required this.type,
    this.task,
    this.taskTitle,
    this.fullTaskContext,
    this.stepText,
    this.duration,
    this.suggestedMinutes,
    this.selectedMinutes,
    this.availableMinutes,
    required this.label,
    this.status = 'ready',
    this.sourceId,
  });

  factory StructuredActionModel.fromJson(Map<String, dynamic> json) {
    final parsedDur = json['duration'] as int?;
    final parsedSuggested = (json['suggested_minutes'] as int?) ?? parsedDur;
    final parsedSelected =
        (json['selected_minutes'] as int?) ?? parsedSuggested;
    return StructuredActionModel(
      type: (json['type'] as String?) ?? '',
      task: json['task'] as String?,
      taskTitle: (json['task_title'] as String?) ?? (json['task'] as String?),
      fullTaskContext: json['full_task_context'] as String?,
      stepText: json['step_text'] as String?,
      duration: parsedDur,
      suggestedMinutes: parsedSuggested,
      selectedMinutes: parsedSelected,
      availableMinutes: json['available_minutes'] as int?,
      label: (json['label'] as String?) ?? '',
      status: (json['status'] as String?) ?? 'ready',
      sourceId: json['source_id'] as String?,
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
  final StartSuggestionModel? startSuggestion;
  final PlanDraftModel? planDraft;
  final RecurrenceDraftModel? recurrenceDraft;
  final PreferenceSuggestionModel? preferenceSuggestion;
  final List<StructuredActionModel> structuredActions;
  final String? detectedIntent;
  final String deliveryState; // 'sending' | 'sent' | 'failed' | 'queued'
  final bool sendFailed;
  final String? failedDraftText;
  final String? clientRequestId;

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
    this.startSuggestion,
    this.planDraft,
    this.recurrenceDraft,
    this.preferenceSuggestion,
    this.structuredActions = const [],
    this.detectedIntent,
    this.deliveryState = 'sent',
    this.sendFailed = false,
    this.failedDraftText,
    this.clientRequestId,
  });

  ChatMessageModel copyWith({
    String? id,
    String? content,
    String? deliveryState,
    bool? sendFailed,
    String? failedDraftText,
  }) {
    return ChatMessageModel(
      id: id ?? this.id,
      role: role,
      content: content ?? this.content,
      mediaType: mediaType,
      isIncognito: isIncognito,
      createdAt: createdAt,
      crisisSupport: crisisSupport,
      localImageBytes: localImageBytes,
      createdReminders: createdReminders,
      startSuggestion: startSuggestion,
      planDraft: planDraft,
      recurrenceDraft: recurrenceDraft,
      preferenceSuggestion: preferenceSuggestion,
      structuredActions: structuredActions,
      detectedIntent: detectedIntent,
      deliveryState: deliveryState ?? this.deliveryState,
      sendFailed: sendFailed ?? this.sendFailed,
      failedDraftText: failedDraftText ?? this.failedDraftText,
      clientRequestId: clientRequestId,
    );
  }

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

class TaskStepModel {
  final String id;
  final String title;
  final bool isDone;
  final int position;

  const TaskStepModel({
    required this.id,
    required this.title,
    this.isDone = false,
    this.position = 0,
  });

  factory TaskStepModel.fromJson(Map<String, dynamic> json) {
    return TaskStepModel(
      id: (json['id'] as String?) ?? '',
      title: (json['title'] as String?) ?? '',
      isDone: (json['is_done'] as bool?) ?? false,
      position: (json['position'] as int?) ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
        if (id.isNotEmpty) 'id': id,
        'title': title,
        'is_done': isDone,
        'position': position,
      };

  TaskStepModel copyWith({
    String? id,
    String? title,
    bool? isDone,
    int? position,
  }) {
    return TaskStepModel(
      id: id ?? this.id,
      title: title ?? this.title,
      isDone: isDone ?? this.isDone,
      position: position ?? this.position,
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
  final Map<String, dynamic>? recurrenceRule;
  final String? recurrenceDescription;
  final String? recurrenceSeriesId;
  final bool recurrencePaused;
  final List<TaskStepModel> steps;

  const ReminderModel({
    required this.id,
    required this.title,
    this.notes,
    required this.dueAt,
    required this.status,
    required this.snoozeCount,
    required this.passCount,
    this.emailSentAt,
    this.recurrenceRule,
    this.recurrenceDescription,
    this.recurrenceSeriesId,
    this.recurrencePaused = false,
    this.steps = const [],
  });

  int get doneStepsCount => steps.where((s) => s.isDone).length;
  String? get stepsProgressLabel =>
      steps.isEmpty ? null : '$doneStepsCount من ${steps.length}';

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
      recurrenceRule: json['recurrence_rule'] is Map
          ? Map<String, dynamic>.from(json['recurrence_rule'] as Map)
          : null,
      recurrenceDescription: json['recurrence_description'] as String?,
      recurrenceSeriesId: json['recurrence_series_id'] as String?,
      recurrencePaused: (json['recurrence_paused'] as bool?) ?? false,
      steps: ((json['steps'] as List<dynamic>?) ?? const [])
          .map((e) => TaskStepModel.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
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
  final bool weeklyReviewEnabled;
  final int completedReminders7d;
  final int completedPlanItems7d;
  final int snoozedReminders7d;
  final int totalSnoozes7d;
  final int focusSessions7d;
  final int focusMinutes7d;
  final int pendingRemindersTotal;
  final String? mostProductiveDay;
  final int moodCheckins7d;
  final Map<String, dynamic> moodBreakdown;
  final double? averageEnergy7d;
  final int bestHabitStreak;
  final int activeHabitsCount;
  final bool insufficientData;
  final String? gentleSuggestion;

  const WeeklyInsightsModel({
    this.weeklyReviewEnabled = true,
    required this.completedReminders7d,
    this.completedPlanItems7d = 0,
    this.snoozedReminders7d = 0,
    this.totalSnoozes7d = 0,
    this.focusSessions7d = 0,
    this.focusMinutes7d = 0,
    required this.pendingRemindersTotal,
    this.mostProductiveDay,
    required this.moodCheckins7d,
    required this.moodBreakdown,
    this.averageEnergy7d,
    required this.bestHabitStreak,
    required this.activeHabitsCount,
    this.insufficientData = false,
    this.gentleSuggestion,
  });

  factory WeeklyInsightsModel.fromJson(Map<String, dynamic> json) {
    final compRem = (json['completed_reminders_7d'] as int?) ?? 0;
    final compPlan = (json['completed_plan_items_7d'] as int?) ?? 0;
    final snoozed = (json['snoozed_reminders_7d'] as int?) ?? 0;
    final focusCnt = (json['focus_sessions_7d'] as int?) ?? 0;
    final moodCnt = (json['mood_checkins_7d'] as int?) ?? 0;
    final inferredInsufficient =
        (compRem + compPlan + snoozed + focusCnt + moodCnt) < 2;
    return WeeklyInsightsModel(
      weeklyReviewEnabled: (json['weekly_review_enabled'] as bool?) ?? true,
      completedReminders7d: compRem,
      completedPlanItems7d: compPlan,
      snoozedReminders7d: snoozed,
      totalSnoozes7d: (json['total_snoozes_7d'] as int?) ?? 0,
      focusSessions7d: focusCnt,
      focusMinutes7d: (json['focus_minutes_7d'] as int?) ?? 0,
      pendingRemindersTotal: (json['pending_reminders_total'] as int?) ?? 0,
      mostProductiveDay: json['most_productive_day'] as String?,
      moodCheckins7d: moodCnt,
      moodBreakdown: Map<String, dynamic>.from(
        (json['mood_breakdown'] as Map<dynamic, dynamic>?) ?? const {},
      ),
      averageEnergy7d: (json['average_energy_7d'] as num?)?.toDouble(),
      bestHabitStreak: (json['best_habit_streak'] as int?) ?? 0,
      activeHabitsCount: (json['active_habits_count'] as int?) ?? 0,
      insufficientData:
          (json['insufficient_data'] as bool?) ?? inferredInsufficient,
      gentleSuggestion: json['gentle_suggestion'] as String?,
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
  final String itemStatus; // unscheduled | scheduled | done
  final List<TaskStepModel> steps;
  final int position;

  const DailyPlanItemModel({
    this.id,
    required this.planDate,
    required this.category,
    required this.details,
    this.remindAtTime,
    this.remindEnabled = false,
    this.reminderId,
    this.isDone = false,
    String? itemStatus,
    this.steps = const [],
    this.position = 0,
  }) : itemStatus = itemStatus ??
            (isDone
                ? 'done'
                : ((remindEnabled && remindAtTime != null)
                    ? 'scheduled'
                    : 'unscheduled'));

  int get doneStepsCount => steps.where((s) => s.isDone).length;
  String? get stepsProgressLabel =>
      steps.isEmpty ? null : '$doneStepsCount من ${steps.length}';

  factory DailyPlanItemModel.fromJson(Map<String, dynamic> json) {
    final isDoneVal = (json['is_done'] as bool?) ?? false;
    final remEnabled = (json['remind_enabled'] as bool?) ?? false;
    final remTime = json['remind_at_time'] as String?;
    return DailyPlanItemModel(
      id: json['id'] as String?,
      planDate: (json['plan_date'] as String?) ?? '',
      category: (json['category'] as String?) ?? 'مذاكرة',
      details: (json['details'] as String?) ?? '',
      remindAtTime: remTime,
      remindEnabled: remEnabled,
      reminderId: json['reminder_id'] as String?,
      isDone: isDoneVal,
      itemStatus: (json['item_status'] as String?) ??
          (isDoneVal
              ? 'done'
              : ((remEnabled && remTime != null && remTime.isNotEmpty)
                  ? 'scheduled'
                  : 'unscheduled')),
      steps: ((json['steps'] as List<dynamic>?) ?? const [])
          .map((e) => TaskStepModel.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      position: (json['position'] as int?) ?? 0,
    );
  }

  Map<String, dynamic> toInputJson() => {
        if (id != null && id!.isNotEmpty) 'id': id,
        'category': category,
        'details': details,
        'remind_at_time': remindAtTime,
        'remind_enabled': remindEnabled,
        'item_status': itemStatus,
        'is_done': isDone,
        if (steps.isNotEmpty) 'steps': steps.map((s) => s.toJson()).toList(),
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

class HelpStartCandidate {
  final String taskTitle;
  final String sourceType;
  final String? sourceId;

  const HelpStartCandidate({
    required this.taskTitle,
    required this.sourceType,
    this.sourceId,
  });

  factory HelpStartCandidate.fromJson(Map<String, dynamic> json) {
    return HelpStartCandidate(
      taskTitle: (json['task_title'] as String?) ?? '',
      sourceType: (json['source_type'] as String?) ?? 'chat',
      sourceId: json['source_id'] as String?,
    );
  }
}

class StartSuggestionModel {
  final bool needsTask;
  final String? question;
  final String taskTitle;
  final String? fullTaskContext;
  final String stepText;
  final int suggestedMinutes;
  final int? availableMinutes;
  final String sourceType;
  final String? sourceId;
  final int shrinkLevel;
  final List<HelpStartCandidate> candidates;

  const StartSuggestionModel({
    this.needsTask = false,
    this.question,
    this.taskTitle = '',
    this.fullTaskContext,
    this.stepText = '',
    this.suggestedMinutes = 5,
    this.availableMinutes,
    this.sourceType = 'chat',
    this.sourceId,
    this.shrinkLevel = 0,
    this.candidates = const [],
  });

  factory StartSuggestionModel.fromJson(Map<String, dynamic> json) {
    return StartSuggestionModel(
      needsTask: (json['needs_task'] as bool?) ?? false,
      question: json['question'] as String?,
      taskTitle: (json['task_title'] as String?) ?? '',
      fullTaskContext: json['full_task_context'] as String?,
      stepText: (json['step_text'] as String?) ?? '',
      suggestedMinutes: (json['suggested_minutes'] as int?) ?? 5,
      availableMinutes: json['available_minutes'] as int?,
      sourceType: (json['source_type'] as String?) ?? 'chat',
      sourceId: json['source_id'] as String?,
      shrinkLevel: (json['shrink_level'] as int?) ?? 0,
      candidates: ((json['candidates'] as List<dynamic>?) ?? const [])
          .map((e) =>
              HelpStartCandidate.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
    );
  }
}

class FocusSessionModel {
  final String id;
  final String userId;
  final String taskTitle;
  final String sourceType;
  final String? sourceId;
  final String? stepText;
  final int durationMinutes;
  final String status; // active | paused | completed | abandoned
  final String? outcome;
  final String startedAt;
  final String targetEndsAt;
  final String? pausedAt;
  final int pausedTotalSeconds;
  final String? whereLeftOff;
  final bool resumeDismissed;
  final bool linkedTaskDone;
  final List<TaskStepModel> linkedSteps;
  final String? endedAt;
  final int remainingSeconds;
  final bool expiredWhileAway;

  const FocusSessionModel({
    required this.id,
    required this.userId,
    required this.taskTitle,
    required this.sourceType,
    this.sourceId,
    this.stepText,
    required this.durationMinutes,
    required this.status,
    this.outcome,
    required this.startedAt,
    required this.targetEndsAt,
    this.pausedAt,
    this.pausedTotalSeconds = 0,
    this.whereLeftOff,
    this.resumeDismissed = false,
    this.linkedTaskDone = false,
    this.linkedSteps = const [],
    this.endedAt,
    required this.remainingSeconds,
    this.expiredWhileAway = false,
  });

  int get selectedMinutes => durationMinutes;

  factory FocusSessionModel.fromJson(Map<String, dynamic> json) {
    return FocusSessionModel(
      id: (json['id'] as String?) ?? '',
      userId: (json['user_id'] as String?) ?? '',
      taskTitle: (json['task_title'] as String?) ?? '',
      sourceType: (json['source_type'] as String?) ?? 'chat',
      sourceId: json['source_id'] as String?,
      stepText: json['step_text'] as String?,
      durationMinutes: (json['duration_minutes'] as int?) ?? 5,
      status: (json['status'] as String?) ?? 'active',
      outcome: json['outcome'] as String?,
      startedAt: (json['started_at'] as String?) ?? '',
      targetEndsAt: (json['target_ends_at'] as String?) ?? '',
      pausedAt: json['paused_at'] as String?,
      pausedTotalSeconds: (json['paused_total_seconds'] as int?) ?? 0,
      whereLeftOff: json['where_left_off'] as String?,
      resumeDismissed: (json['resume_dismissed'] as bool?) ?? false,
      linkedTaskDone: (json['linked_task_done'] as bool?) ?? false,
      linkedSteps: ((json['steps'] as List<dynamic>?) ?? const [])
          .map((e) => TaskStepModel.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      endedAt: json['ended_at'] as String?,
      remainingSeconds: (json['remaining_seconds'] as int?) ?? 0,
      expiredWhileAway: (json['expired_while_away'] as bool?) ?? false,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'user_id': userId,
        'task_title': taskTitle,
        'source_type': sourceType,
        'source_id': sourceId,
        'step_text': stepText,
        'duration_minutes': durationMinutes,
        'status': status,
        'outcome': outcome,
        'started_at': startedAt,
        'target_ends_at': targetEndsAt,
        'paused_at': pausedAt,
        'paused_total_seconds': pausedTotalSeconds,
        'where_left_off': whereLeftOff,
        'resume_dismissed': resumeDismissed,
        'linked_task_done': linkedTaskDone,
        'steps': linkedSteps.map((s) => s.toJson()).toList(),
        'ended_at': endedAt,
        'remaining_seconds': remainingSeconds,
        'expired_while_away': expiredWhileAway,
      };

  /// Computes true wall-clock remaining seconds using UTC timestamps even across background throttling.
  int computeLiveRemainingSeconds({DateTime? nowUtc}) {
    if (status == 'completed' || status == 'abandoned') return 0;
    final totalCap = durationMinutes * 60;
    final target = DateTime.tryParse(targetEndsAt)?.toUtc();
    if (target == null) return remainingSeconds.clamp(0, totalCap);
    if (status == 'paused') {
      final paused = pausedAt != null ? DateTime.tryParse(pausedAt!)?.toUtc() : null;
      if (paused != null) {
        return target.difference(paused).inSeconds.clamp(0, totalCap);
      }
      return remainingSeconds.clamp(0, totalCap);
    }
    final now = (nowUtc ?? DateTime.now()).toUtc();
    return target.difference(now).inSeconds.clamp(0, totalCap);
  }

  bool isExpiredNow({DateTime? nowUtc}) {
    if (status != 'active') return false;
    final target = DateTime.tryParse(targetEndsAt)?.toUtc();
    if (target == null) return expiredWhileAway;
    final now = (nowUtc ?? DateTime.now()).toUtc();
    return !now.isBefore(target);
  }
}

class PlanDraftModel {
  final String planDate;
  final List<DailyPlanItemModel> items;
  final String summaryNote;
  final bool saved;

  const PlanDraftModel({
    required this.planDate,
    required this.items,
    this.summaryNote = '',
    this.saved = false,
  });

  factory PlanDraftModel.fromJson(Map<String, dynamic> json) {
    final pDate = (json['plan_date'] as String?) ?? '';
    return PlanDraftModel(
      planDate: pDate,
      items: ((json['items'] as List<dynamic>?) ?? const []).map((raw) {
        final m = Map<String, dynamic>.from(raw as Map);
        m['plan_date'] = (m['plan_date'] as String?) ?? pDate;
        return DailyPlanItemModel.fromJson(m);
      }).toList(),
      summaryNote: (json['summary_note'] as String?) ?? '',
      saved: (json['auto_saved'] as bool?) ?? false,
    );
  }
}

class RecurrenceDraftModel {
  final String title;
  final Map<String, dynamic> rule;
  final String recurrenceDescription;
  final String nextDueAt;
  final String? notes;
  final String? limitationNote;

  const RecurrenceDraftModel({
    required this.title,
    required this.rule,
    required this.recurrenceDescription,
    required this.nextDueAt,
    this.notes,
    this.limitationNote,
  });

  factory RecurrenceDraftModel.fromJson(Map<String, dynamic> json) {
    return RecurrenceDraftModel(
      title: (json['title'] as String?) ?? '',
      rule: Map<String, dynamic>.from((json['rule'] as Map?) ?? const {}),
      recurrenceDescription: (json['recurrence_description'] as String?) ?? '',
      nextDueAt: (json['next_due_at'] as String?) ?? '',
      notes: json['notes'] as String?,
      limitationNote: json['limitation_note'] as String?,
    );
  }
}

class PreferenceSuggestionModel {
  final String preferenceKey;
  final String preferenceValue;
  final String displayLabelAr;
  final String questionAr;

  const PreferenceSuggestionModel({
    required this.preferenceKey,
    required this.preferenceValue,
    required this.displayLabelAr,
    this.questionAr = 'تحب أحفظ التفضيل ده؟',
  });

  factory PreferenceSuggestionModel.fromJson(Map<String, dynamic> json) {
    return PreferenceSuggestionModel(
      preferenceKey: (json['preference_key'] as String?) ?? '',
      preferenceValue: (json['preference_value'] as String?) ?? '',
      displayLabelAr: (json['display_label_ar'] as String?) ?? '',
      questionAr: (json['question_ar'] as String?) ?? 'تحب أحفظ التفضيل ده؟',
    );
  }
}

class ChatThreadModel {
  final String id;
  final String userId;
  final String title;
  final int messageCount;
  final String lastMessagePreview;
  final String createdAt;
  final String updatedAt;

  const ChatThreadModel({
    required this.id,
    required this.userId,
    required this.title,
    this.messageCount = 0,
    this.lastMessagePreview = '',
    this.createdAt = '',
    this.updatedAt = '',
  });

  factory ChatThreadModel.fromJson(Map<String, dynamic> json) {
    return ChatThreadModel(
      id: (json['id'] as String?) ?? '',
      userId: (json['user_id'] as String?) ?? '',
      title: (json['title'] as String?) ?? 'محادثة جديدة',
      messageCount: (json['message_count'] as num?)?.toInt() ?? 0,
      lastMessagePreview: (json['last_message_preview'] as String?) ?? '',
      createdAt: (json['created_at'] as String?) ?? '',
      updatedAt: (json['updated_at'] as String?) ?? '',
    );
  }

  ChatThreadModel copyWith({
    String? title,
    int? messageCount,
    String? lastMessagePreview,
    String? updatedAt,
  }) {
    return ChatThreadModel(
      id: id,
      userId: userId,
      title: title ?? this.title,
      messageCount: messageCount ?? this.messageCount,
      lastMessagePreview: lastMessagePreview ?? this.lastMessagePreview,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}

class DailyClosureIncompleteItemModel {
  final String id;
  final String planDate;
  final String category;
  final String details;
  final String? remindAtTime;
  final bool remindEnabled;
  final String? reminderId;
  final bool hasLinkedReminder;
  final String? reminderDueAt;
  final String? reminderTitle;

  const DailyClosureIncompleteItemModel({
    required this.id,
    required this.planDate,
    required this.category,
    required this.details,
    this.remindAtTime,
    this.remindEnabled = false,
    this.reminderId,
    this.hasLinkedReminder = false,
    this.reminderDueAt,
    this.reminderTitle,
  });

  factory DailyClosureIncompleteItemModel.fromJson(Map<String, dynamic> json) {
    return DailyClosureIncompleteItemModel(
      id: (json['id'] as String?) ?? '',
      planDate: (json['plan_date'] as String?) ?? '',
      category: (json['category'] as String?) ?? 'مهامي',
      details: (json['details'] as String?) ?? '',
      remindAtTime: json['remind_at_time'] as String?,
      remindEnabled: (json['remind_enabled'] as bool?) ?? false,
      reminderId: json['reminder_id'] as String?,
      hasLinkedReminder: (json['has_linked_reminder'] as bool?) ?? false,
      reminderDueAt: json['reminder_due_at'] as String?,
      reminderTitle: json['reminder_title'] as String?,
    );
  }
}

class DailyClosureRecordModel {
  final String id;
  final String closureDate;
  final int completedCount;
  final int incompleteCount;
  final int focusSessionsCount;
  final int focusMinutesTotal;
  final List<Map<String, dynamic>> decisions;
  final List<Map<String, dynamic>> tomorrowPriorities;
  final String? note;

  const DailyClosureRecordModel({
    required this.id,
    required this.closureDate,
    required this.completedCount,
    required this.incompleteCount,
    required this.focusSessionsCount,
    required this.focusMinutesTotal,
    this.decisions = const [],
    this.tomorrowPriorities = const [],
    this.note,
  });

  factory DailyClosureRecordModel.fromJson(Map<String, dynamic> json) {
    return DailyClosureRecordModel(
      id: (json['id'] as String?) ?? '',
      closureDate: (json['closure_date'] as String?) ?? '',
      completedCount: (json['completed_count'] as int?) ?? 0,
      incompleteCount: (json['incomplete_count'] as int?) ?? 0,
      focusSessionsCount: (json['focus_sessions_count'] as int?) ?? 0,
      focusMinutesTotal: (json['focus_minutes_total'] as int?) ?? 0,
      decisions: ((json['decisions'] as List<dynamic>?) ?? const [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList(),
      tomorrowPriorities:
          ((json['tomorrow_priorities'] as List<dynamic>?) ?? const [])
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList(),
      note: json['note'] as String?,
    );
  }
}

class DailyClosureSummaryModel {
  final String planDate;
  final String tomorrowDate;
  final int completedCount;
  final int incompleteCount;
  final int focusSessionsCount;
  final int focusMinutesTotal;
  final int focusSecondsTotal;
  final FocusSessionModel? activeFocusSession;
  final List<DailyPlanItemModel> completedItems;
  final List<DailyClosureIncompleteItemModel> incompleteItems;
  final List<DailyPlanItemModel> tomorrowItems;
  final DailyClosureRecordModel? existingClosure;
  final bool hasSufficientData;
  final bool saved;

  const DailyClosureSummaryModel({
    required this.planDate,
    required this.tomorrowDate,
    required this.completedCount,
    required this.incompleteCount,
    required this.focusSessionsCount,
    required this.focusMinutesTotal,
    this.focusSecondsTotal = 0,
    this.activeFocusSession,
    this.completedItems = const [],
    this.incompleteItems = const [],
    this.tomorrowItems = const [],
    this.existingClosure,
    required this.hasSufficientData,
    this.saved = false,
  });

  factory DailyClosureSummaryModel.fromJson(Map<String, dynamic> json) {
    return DailyClosureSummaryModel(
      planDate: (json['plan_date'] as String?) ?? '',
      tomorrowDate: (json['tomorrow_date'] as String?) ?? '',
      completedCount: (json['completed_count'] as int?) ?? 0,
      incompleteCount: (json['incomplete_count'] as int?) ?? 0,
      focusSessionsCount: (json['focus_sessions_count'] as int?) ?? 0,
      focusMinutesTotal: (json['focus_minutes_total'] as int?) ?? 0,
      focusSecondsTotal: (json['focus_seconds_total'] as int?) ?? 0,
      activeFocusSession: json['active_focus_session'] != null
          ? FocusSessionModel.fromJson(
              Map<String, dynamic>.from(json['active_focus_session'] as Map),
            )
          : null,
      completedItems: ((json['completed_items'] as List<dynamic>?) ?? const [])
          .map((e) =>
              DailyPlanItemModel.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      incompleteItems:
          ((json['incomplete_items'] as List<dynamic>?) ?? const [])
              .map((e) => DailyClosureIncompleteItemModel.fromJson(
                  Map<String, dynamic>.from(e as Map)))
              .toList(),
      tomorrowItems: ((json['tomorrow_items'] as List<dynamic>?) ?? const [])
          .map((e) =>
              DailyPlanItemModel.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      existingClosure: json['existing_closure'] != null
          ? DailyClosureRecordModel.fromJson(
              Map<String, dynamic>.from(json['existing_closure'] as Map),
            )
          : null,
      hasSufficientData: (json['has_sufficient_data'] as bool?) ?? false,
      saved: (json['saved'] as bool?) ?? false,
    );
  }
}
