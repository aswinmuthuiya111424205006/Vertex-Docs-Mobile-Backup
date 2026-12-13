import '../../../core/network/api_exceptions.dart';

class AssistantUsageModel {
  final String plan;
  final String tierName;
  final String date;
  final int messagesUsed;
  final int messagesRemaining;
  final int dailyMessageLimit;
  final bool messageLimitReached;
  final double voiceMinutesUsed;
  final double voiceMinutesRemaining;
  final double dailyVoiceMinutes;
  final bool voiceLimitReached;
  final int recommendationsUsed;
  final int dailyRecommendations;
  final int summariesUsed;
  final int dailySummaries;
  final int workflowsUsed;
  final int dailyWorkflows;
  final DateTime resetAt;
  final bool upgradeAvailable;

  const AssistantUsageModel({
    required this.plan,
    required this.tierName,
    required this.date,
    required this.messagesUsed,
    required this.messagesRemaining,
    required this.dailyMessageLimit,
    required this.messageLimitReached,
    required this.voiceMinutesUsed,
    required this.voiceMinutesRemaining,
    required this.dailyVoiceMinutes,
    required this.voiceLimitReached,
    required this.recommendationsUsed,
    required this.dailyRecommendations,
    required this.summariesUsed,
    required this.dailySummaries,
    required this.workflowsUsed,
    required this.dailyWorkflows,
    required this.resetAt,
    required this.upgradeAvailable,
  });

  AssistantUsageModel copyWith({
    String? plan,
    String? tierName,
    String? date,
    int? messagesUsed,
    int? messagesRemaining,
    int? dailyMessageLimit,
    bool? messageLimitReached,
    double? voiceMinutesUsed,
    double? voiceMinutesRemaining,
    double? dailyVoiceMinutes,
    bool? voiceLimitReached,
    int? recommendationsUsed,
    int? dailyRecommendations,
    int? summariesUsed,
    int? dailySummaries,
    int? workflowsUsed,
    int? dailyWorkflows,
    DateTime? resetAt,
    bool? upgradeAvailable,
  }) {
    return AssistantUsageModel(
      plan: plan ?? this.plan,
      tierName: tierName ?? this.tierName,
      date: date ?? this.date,
      messagesUsed: messagesUsed ?? this.messagesUsed,
      messagesRemaining: messagesRemaining ?? this.messagesRemaining,
      dailyMessageLimit: dailyMessageLimit ?? this.dailyMessageLimit,
      messageLimitReached: messageLimitReached ?? this.messageLimitReached,
      voiceMinutesUsed: voiceMinutesUsed ?? this.voiceMinutesUsed,
      voiceMinutesRemaining:
          voiceMinutesRemaining ?? this.voiceMinutesRemaining,
      dailyVoiceMinutes: dailyVoiceMinutes ?? this.dailyVoiceMinutes,
      voiceLimitReached: voiceLimitReached ?? this.voiceLimitReached,
      recommendationsUsed: recommendationsUsed ?? this.recommendationsUsed,
      dailyRecommendations: dailyRecommendations ?? this.dailyRecommendations,
      summariesUsed: summariesUsed ?? this.summariesUsed,
      dailySummaries: dailySummaries ?? this.dailySummaries,
      workflowsUsed: workflowsUsed ?? this.workflowsUsed,
      dailyWorkflows: dailyWorkflows ?? this.dailyWorkflows,
      resetAt: resetAt ?? this.resetAt,
      upgradeAvailable: upgradeAvailable ?? this.upgradeAvailable,
    );
  }

  bool get isPro => plan.startsWith('PRO');

  double get messageProgress => dailyMessageLimit > 0
      ? (messagesUsed / dailyMessageLimit).clamp(0.0, 1.0)
      : 0.0;

  double get voiceProgress => dailyVoiceMinutes > 0
      ? (voiceMinutesUsed / dailyVoiceMinutes).clamp(0.0, 1.0)
      : 0.0;

  factory AssistantUsageModel.fromJson(Map<String, dynamic> json) {
    final usage = json['usage'] is Map<String, dynamic>
        ? json['usage'] as Map<String, dynamic>
        : <String, dynamic>{};

    return AssistantUsageModel(
      plan: json['plan'] as String? ?? 'FREE',
      tierName: json['tierName'] as String? ?? 'Free Tier',
      date: json['date'] as String? ?? '',
      messagesUsed: (usage['messagesUsed'] as num?)?.toInt() ?? 0,
      messagesRemaining: (usage['messagesRemaining'] as num?)?.toInt() ?? 20,
      dailyMessageLimit: (usage['dailyMessageLimit'] as num?)?.toInt() ?? 20,
      messageLimitReached: usage['messageLimitReached'] as bool? ?? false,
      voiceMinutesUsed: (usage['voiceMinutesUsed'] as num?)?.toDouble() ?? 0.0,
      voiceMinutesRemaining:
          (usage['voiceMinutesRemaining'] as num?)?.toDouble() ?? 5.0,
      dailyVoiceMinutes:
          (usage['dailyVoiceMinutes'] as num?)?.toDouble() ?? 5.0,
      voiceLimitReached: usage['voiceLimitReached'] as bool? ?? false,
      recommendationsUsed: (usage['recommendationsUsed'] as num?)?.toInt() ?? 0,
      dailyRecommendations:
          (usage['dailyRecommendations'] as num?)?.toInt() ?? 20,
      summariesUsed: (usage['summariesUsed'] as num?)?.toInt() ?? 0,
      dailySummaries: (usage['dailySummaries'] as num?)?.toInt() ?? 3,
      workflowsUsed: (usage['workflowsUsed'] as num?)?.toInt() ?? 0,
      dailyWorkflows: (usage['dailyWorkflows'] as num?)?.toInt() ?? 2,
      resetAt: json['resetAt'] != null
          ? (DateTime.tryParse(json['resetAt'].toString()) ??
                DateTime.now().add(const Duration(hours: 12)))
          : DateTime.now().add(const Duration(hours: 12)),
      upgradeAvailable: json['upgradeAvailable'] as bool? ?? true,
    );
  }

  /// Factory for a default initial free plan before network fetch
  factory AssistantUsageModel.initialFree() {
    return AssistantUsageModel(
      plan: 'FREE',
      tierName: 'Free Tier',
      date: DateTime.now().toIso8601String().split('T')[0],
      messagesUsed: 0,
      messagesRemaining: 20,
      dailyMessageLimit: 20,
      messageLimitReached: false,
      voiceMinutesUsed: 0.0,
      voiceMinutesRemaining: 5.0,
      dailyVoiceMinutes: 5.0,
      voiceLimitReached: false,
      recommendationsUsed: 0,
      dailyRecommendations: 20,
      summariesUsed: 0,
      dailySummaries: 3,
      workflowsUsed: 0,
      dailyWorkflows: 2,
      resetAt: DateTime.now().add(const Duration(hours: 12)),
      upgradeAvailable: true,
    );
  }
}

/// Custom exception thrown when backend responds with 429 USAGE_LIMIT_REACHED
class UsageLimitReachedException implements Exception {
  final String message;
  final String code;
  final String limitType;
  final num used;
  final num limit;
  final DateTime? resetAt;
  final bool upgradeAvailable;

  UsageLimitReachedException({
    required this.message,
    this.code = 'USAGE_LIMIT_REACHED',
    this.limitType = 'MESSAGES',
    this.used = 0,
    this.limit = 0,
    this.resetAt,
    this.upgradeAvailable = true,
  });

  factory UsageLimitReachedException.fromMap(Map<String, dynamic> map) {
    return UsageLimitReachedException(
      message:
          map['message'] as String? ??
          'You have reached your daily AI usage limit.',
      code: map['code'] as String? ?? 'USAGE_LIMIT_REACHED',
      limitType: map['limitType'] as String? ?? 'MESSAGES',
      used: (map['used'] as num?) ?? 0,
      limit: (map['limit'] as num?) ?? 0,
      resetAt: map['resetAt'] != null
          ? DateTime.tryParse(map['resetAt'].toString())
          : null,
      upgradeAvailable: map['upgradeAvailable'] as bool? ?? true,
    );
  }

  factory UsageLimitReachedException.fromApiException(
    ApiException apiException,
  ) {
    final raw = apiException.rawBody;
    if (raw != null) {
      return UsageLimitReachedException.fromMap(raw);
    }
    return UsageLimitReachedException(message: apiException.message);
  }

  @override
  String toString() => message;
}
