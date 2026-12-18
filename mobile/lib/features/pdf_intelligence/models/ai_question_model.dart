enum QuestionType {
  multipleChoice,
  trueFalse,
  fillInTheBlanks,
  shortAnswer,
  longAnswer,
  matchTheFollowing,
  assertionReason,
  numerical,
  conceptual,
  interview,
  examPrep;

  String get apiValue {
    switch (this) {
      case QuestionType.multipleChoice:
        return 'MCQ';
      case QuestionType.trueFalse:
        return 'TRUE_FALSE';
      case QuestionType.fillInTheBlanks:
        return 'FILL_IN_THE_BLANKS';
      case QuestionType.shortAnswer:
        return 'SHORT_ANSWER';
      case QuestionType.longAnswer:
        return 'LONG_ANSWER';
      case QuestionType.matchTheFollowing:
        return 'MATCH_THE_FOLLOWING';
      case QuestionType.assertionReason:
        return 'ASSERTION_REASON';
      case QuestionType.numerical:
        return 'NUMERICAL';
      case QuestionType.conceptual:
        return 'CONCEPTUAL';
      case QuestionType.interview:
        return 'INTERVIEW';
      case QuestionType.examPrep:
        return 'EXAM_PREP';
    }
  }

  String get displayName {
    switch (this) {
      case QuestionType.multipleChoice:
        return 'MCQ';
      case QuestionType.trueFalse:
        return 'True / False';
      case QuestionType.fillInTheBlanks:
        return 'Fill in Blanks';
      case QuestionType.shortAnswer:
        return 'Short Answer';
      case QuestionType.longAnswer:
        return 'Long Answer';
      case QuestionType.matchTheFollowing:
        return 'Match Following';
      case QuestionType.assertionReason:
        return 'Assertion & Reason';
      case QuestionType.numerical:
        return 'Numerical';
      case QuestionType.conceptual:
        return 'Conceptual';
      case QuestionType.interview:
        return 'Interview';
      case QuestionType.examPrep:
        return 'Exam Prep';
    }
  }

  static QuestionType fromString(String? val) {
    switch (val?.toUpperCase()) {
      case 'MCQ':
      case 'MULTIPLE_CHOICE':
        return QuestionType.multipleChoice;
      case 'TRUE_FALSE':
      case 'TF':
        return QuestionType.trueFalse;
      case 'FILL_IN_THE_BLANKS':
      case 'FILL_BLANK':
        return QuestionType.fillInTheBlanks;
      case 'SHORT_ANSWER':
        return QuestionType.shortAnswer;
      case 'LONG_ANSWER':
        return QuestionType.longAnswer;
      case 'MATCH_THE_FOLLOWING':
      case 'MATCH':
        return QuestionType.matchTheFollowing;
      case 'ASSERTION_REASON':
        return QuestionType.assertionReason;
      case 'NUMERICAL':
        return QuestionType.numerical;
      case 'CONCEPTUAL':
        return QuestionType.conceptual;
      case 'INTERVIEW':
        return QuestionType.interview;
      case 'EXAM_PREP':
        return QuestionType.examPrep;
      default:
        return QuestionType.multipleChoice;
    }
  }
}

enum QuestionDifficulty {
  easy,
  medium,
  hard,
  mixed;

  String get apiValue => name.toUpperCase();

  String get displayName {
    switch (this) {
      case QuestionDifficulty.easy:
        return 'Easy';
      case QuestionDifficulty.medium:
        return 'Medium';
      case QuestionDifficulty.hard:
        return 'Hard';
      case QuestionDifficulty.mixed:
        return 'Mixed';
    }
  }

  static QuestionDifficulty fromString(String? val) {
    switch (val?.toUpperCase()) {
      case 'EASY':
        return QuestionDifficulty.easy;
      case 'HARD':
        return QuestionDifficulty.hard;
      case 'MIXED':
        return QuestionDifficulty.mixed;
      case 'MEDIUM':
      default:
        return QuestionDifficulty.medium;
    }
  }
}

enum QuestionExportVariant {
  withExplanations,
  questionsOnly,
  answerKeyOnly;

  String get apiValue {
    switch (this) {
      case QuestionExportVariant.withExplanations:
        return 'WITH_EXPLANATIONS';
      case QuestionExportVariant.questionsOnly:
        return 'QUESTIONS_ONLY';
      case QuestionExportVariant.answerKeyOnly:
        return 'ANSWER_KEY_ONLY';
    }
  }

  String get label {
    switch (this) {
      case QuestionExportVariant.withExplanations:
        return 'Questions + Answers & Explanations';
      case QuestionExportVariant.questionsOnly:
        return 'Questions Only (Test Paper)';
      case QuestionExportVariant.answerKeyOnly:
        return 'Answer Key Separately';
    }
  }
}

class GeneratedQuestion {
  final String id;
  String question;
  final QuestionType type;
  final QuestionDifficulty difficulty;
  String topic;
  List<String> options;
  String correctAnswer;
  String explanation;
  final int pageReference;
  final String groundedSnippet;
  final bool verified;
  bool selectedForExport;
  bool userEdited;
  String? userAnswer;
  bool? isCorrect;

  GeneratedQuestion({
    required this.id,
    required this.question,
    required this.type,
    required this.difficulty,
    this.topic = 'Core Concept',
    this.options = const [],
    required this.correctAnswer,
    required this.explanation,
    required this.pageReference,
    required this.groundedSnippet,
    this.verified = true,
    this.selectedForExport = true,
    this.userEdited = false,
    this.userAnswer,
    this.isCorrect,
  });

  factory GeneratedQuestion.fromJson(Map<String, dynamic> json) {
    return GeneratedQuestion(
      id: json['id'] as String? ?? 'q_${DateTime.now().millisecondsSinceEpoch}',
      question: json['question'] as String? ?? '',
      type: QuestionType.fromString(json['type'] as String?),
      difficulty: QuestionDifficulty.fromString(json['difficulty'] as String?),
      topic: json['topic'] as String? ?? 'Core Concept',
      options:
          (json['options'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          [],
      correctAnswer: json['correctAnswer'] as String? ?? '',
      explanation: json['explanation'] as String? ?? '',
      pageReference: (json['pageReference'] as num?)?.toInt() ?? 1,
      groundedSnippet: json['groundedSnippet'] as String? ?? '',
      verified: json['verified'] as bool? ?? true,
      userAnswer: json['userAnswer'] as String?,
      isCorrect: json['isCorrect'] as bool?,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'question': question,
    'type': type.apiValue,
    'difficulty': difficulty.apiValue,
    'topic': topic,
    'options': options,
    'correctAnswer': correctAnswer,
    'explanation': explanation,
    'pageReference': pageReference,
    'groundedSnippet': groundedSnippet,
    'verified': verified,
    'userAnswer': userAnswer,
    'isCorrect': isCorrect,
  };

  GeneratedQuestion copyWith({
    String? id,
    String? question,
    QuestionType? type,
    QuestionDifficulty? difficulty,
    String? topic,
    List<String>? options,
    String? correctAnswer,
    String? explanation,
    int? pageReference,
    String? groundedSnippet,
    bool? verified,
    bool? selectedForExport,
    bool? userEdited,
    String? userAnswer,
    bool? isCorrect,
  }) {
    return GeneratedQuestion(
      id: id ?? this.id,
      question: question ?? this.question,
      type: type ?? this.type,
      difficulty: difficulty ?? this.difficulty,
      topic: topic ?? this.topic,
      options: options ?? List.from(this.options),
      correctAnswer: correctAnswer ?? this.correctAnswer,
      explanation: explanation ?? this.explanation,
      pageReference: pageReference ?? this.pageReference,
      groundedSnippet: groundedSnippet ?? this.groundedSnippet,
      verified: verified ?? this.verified,
      selectedForExport: selectedForExport ?? this.selectedForExport,
      userEdited: userEdited ?? this.userEdited,
      userAnswer: userAnswer ?? this.userAnswer,
      isCorrect: isCorrect ?? this.isCorrect,
    );
  }
}

class QuestionValidationSummary {
  final int totalGenerated;
  final int passedValidation;
  final int regeneratedCount;
  final int rejectedCount;
  final List<String> warnings;

  const QuestionValidationSummary({
    required this.totalGenerated,
    required this.passedValidation,
    required this.regeneratedCount,
    required this.rejectedCount,
    this.warnings = const [],
  });

  factory QuestionValidationSummary.fromJson(Map<String, dynamic> json) {
    return QuestionValidationSummary(
      totalGenerated: (json['totalGenerated'] as num?)?.toInt() ?? 0,
      passedValidation: (json['passedValidation'] as num?)?.toInt() ?? 0,
      regeneratedCount: (json['regeneratedCount'] as num?)?.toInt() ?? 0,
      rejectedCount: (json['rejectedCount'] as num?)?.toInt() ?? 0,
      warnings: (json['warnings'] as List<dynamic>? ?? [])
          .map((e) => e.toString())
          .toList(),
    );
  }
}

class QuestionSetResult {
  final String documentTitle;
  final int totalPages;
  final List<GeneratedQuestion> questions;
  final QuestionValidationSummary? validation;
  final int durationMs;
  final String jobId;
  final DateTime generatedAt;

  QuestionSetResult({
    required this.documentTitle,
    required this.totalPages,
    required this.questions,
    this.validation,
    required this.durationMs,
    required this.jobId,
    required this.generatedAt,
  });

  factory QuestionSetResult.fromJson(Map<String, dynamic> json) {
    final valRaw = json['validation'] as Map<String, dynamic>?;
    return QuestionSetResult(
      documentTitle: json['documentTitle'] as String? ?? 'Generated Questions',
      totalPages: (json['totalPages'] as num?)?.toInt() ?? 1,
      questions:
          (json['questions'] as List<dynamic>?)
              ?.map(
                (q) => GeneratedQuestion.fromJson(q as Map<String, dynamic>),
              )
              .toList() ??
          [],
      validation: valRaw != null
          ? QuestionValidationSummary.fromJson(valRaw)
          : null,
      durationMs: (json['durationMs'] as num?)?.toInt() ?? 0,
      jobId: json['jobId'] as String? ?? '',
      generatedAt: DateTime.now(),
    );
  }
}
