enum QuestionType {
  multipleChoice,
  trueFalse,
  shortAnswer,
  longAnswer,
  interview,
  examPrep;

  String get apiValue {
    switch (this) {
      case QuestionType.multipleChoice:
        return 'MCQ';
      case QuestionType.trueFalse:
        return 'TRUE_FALSE';
      case QuestionType.shortAnswer:
        return 'SHORT_ANSWER';
      case QuestionType.longAnswer:
        return 'LONG_ANSWER';
      case QuestionType.interview:
        return 'INTERVIEW';
      case QuestionType.examPrep:
        return 'EXAM_PREP';
    }
  }

  String get displayName {
    switch (this) {
      case QuestionType.multipleChoice:
        return 'Multiple Choice';
      case QuestionType.trueFalse:
        return 'True / False';
      case QuestionType.shortAnswer:
        return 'Short Answer';
      case QuestionType.longAnswer:
        return 'Long Answer';
      case QuestionType.interview:
        return 'Interview Question';
      case QuestionType.examPrep:
        return 'Exam Preparation';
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
      case 'SHORT_ANSWER':
        return QuestionType.shortAnswer;
      case 'LONG_ANSWER':
        return QuestionType.longAnswer;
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
  hard;

  String get apiValue => name.toUpperCase();

  String get displayName {
    switch (this) {
      case QuestionDifficulty.easy:
        return 'Easy';
      case QuestionDifficulty.medium:
        return 'Medium';
      case QuestionDifficulty.hard:
        return 'Hard';
    }
  }

  static QuestionDifficulty fromString(String? val) {
    switch (val?.toUpperCase()) {
      case 'EASY':
        return QuestionDifficulty.easy;
      case 'HARD':
        return QuestionDifficulty.hard;
      case 'MEDIUM':
      default:
        return QuestionDifficulty.medium;
    }
  }
}

class GeneratedQuestion {
  final String id;
  String question;
  final QuestionType type;
  final QuestionDifficulty difficulty;
  List<String> options;
  String correctAnswer;
  String explanation;
  final int pageReference;
  final String groundedSnippet;
  String? userAnswer;
  bool? isCorrect;

  GeneratedQuestion({
    required this.id,
    required this.question,
    required this.type,
    required this.difficulty,
    this.options = const [],
    required this.correctAnswer,
    required this.explanation,
    required this.pageReference,
    required this.groundedSnippet,
    this.userAnswer,
    this.isCorrect,
  });

  factory GeneratedQuestion.fromJson(Map<String, dynamic> json) {
    return GeneratedQuestion(
      id: json['id'] as String? ?? 'q_${DateTime.now().millisecondsSinceEpoch}',
      question: json['question'] as String? ?? '',
      type: QuestionType.fromString(json['type'] as String?),
      difficulty: QuestionDifficulty.fromString(json['difficulty'] as String?),
      options:
          (json['options'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          [],
      correctAnswer: json['correctAnswer'] as String? ?? '',
      explanation: json['explanation'] as String? ?? '',
      pageReference: (json['pageReference'] as num?)?.toInt() ?? 1,
      groundedSnippet: json['groundedSnippet'] as String? ?? '',
      userAnswer: json['userAnswer'] as String?,
      isCorrect: json['isCorrect'] as bool?,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'question': question,
    'type': type.apiValue,
    'difficulty': difficulty.apiValue,
    'options': options,
    'correctAnswer': correctAnswer,
    'explanation': explanation,
    'pageReference': pageReference,
    'groundedSnippet': groundedSnippet,
    'userAnswer': userAnswer,
    'isCorrect': isCorrect,
  };

  GeneratedQuestion copyWith({
    String? id,
    String? question,
    QuestionType? type,
    QuestionDifficulty? difficulty,
    List<String>? options,
    String? correctAnswer,
    String? explanation,
    int? pageReference,
    String? groundedSnippet,
    String? userAnswer,
    bool? isCorrect,
  }) {
    return GeneratedQuestion(
      id: id ?? this.id,
      question: question ?? this.question,
      type: type ?? this.type,
      difficulty: difficulty ?? this.difficulty,
      options: options ?? List.from(this.options),
      correctAnswer: correctAnswer ?? this.correctAnswer,
      explanation: explanation ?? this.explanation,
      pageReference: pageReference ?? this.pageReference,
      groundedSnippet: groundedSnippet ?? this.groundedSnippet,
      userAnswer: userAnswer ?? this.userAnswer,
      isCorrect: isCorrect ?? this.isCorrect,
    );
  }
}

class QuestionSetResult {
  final String documentTitle;
  final int totalPages;
  final List<GeneratedQuestion> questions;
  final int durationMs;
  final String jobId;
  final DateTime generatedAt;

  QuestionSetResult({
    required this.documentTitle,
    required this.totalPages,
    required this.questions,
    required this.durationMs,
    required this.jobId,
    required this.generatedAt,
  });

  factory QuestionSetResult.fromJson(Map<String, dynamic> json) {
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
      durationMs: (json['durationMs'] as num?)?.toInt() ?? 0,
      jobId: json['jobId'] as String? ?? '',
      generatedAt: DateTime.now(),
    );
  }
}
