import 'page_citation_model.dart';

class AiMessageModel {
  final String id;
  final String conversationId;
  final String sender; // USER, ASSISTANT, SYSTEM
  final String content;
  final List<PageCitationModel> citations;
  final int? tokensUsed;
  final String? modelName;
  final String status;
  final DateTime createdAt;
  final Map<String, dynamic>? recommendation;
  final String? navigationRoute;
  final List<Map<String, dynamic>>? workflowSteps;
  final List<String>? clarificationQuestions;
  final String? thinking;
  final Map<String, dynamic>? toolCall;
  final String? convertedFilePath;
  final String? executionStage;
  final int? fileSizeBytes;
  final String? fileMimeType;
  final bool isStreaming;

  const AiMessageModel({
    required this.id,
    required this.conversationId,
    required this.sender,
    required this.content,
    this.citations = const [],
    this.tokensUsed,
    this.modelName,
    this.status = 'COMPLETED',
    required this.createdAt,
    this.recommendation,
    this.navigationRoute,
    this.workflowSteps,
    this.clarificationQuestions,
    this.thinking,
    this.toolCall,
    this.convertedFilePath,
    this.executionStage,
    this.fileSizeBytes,
    this.fileMimeType,
    this.isStreaming = false,
  });

  AiMessageModel copyWith({
    String? id,
    String? conversationId,
    String? sender,
    String? content,
    List<PageCitationModel>? citations,
    int? tokensUsed,
    String? modelName,
    String? status,
    DateTime? createdAt,
    Map<String, dynamic>? recommendation,
    String? navigationRoute,
    List<Map<String, dynamic>>? workflowSteps,
    List<String>? clarificationQuestions,
    String? thinking,
    Map<String, dynamic>? toolCall,
    String? convertedFilePath,
    String? executionStage,
    int? fileSizeBytes,
    String? fileMimeType,
    bool? isStreaming,
  }) {
    return AiMessageModel(
      id: id ?? this.id,
      conversationId: conversationId ?? this.conversationId,
      sender: sender ?? this.sender,
      content: content ?? this.content,
      citations: citations ?? this.citations,
      tokensUsed: tokensUsed ?? this.tokensUsed,
      modelName: modelName ?? this.modelName,
      status: status ?? this.status,
      createdAt: createdAt ?? this.createdAt,
      recommendation: recommendation ?? this.recommendation,
      navigationRoute: navigationRoute ?? this.navigationRoute,
      workflowSteps: workflowSteps ?? this.workflowSteps,
      clarificationQuestions:
          clarificationQuestions ?? this.clarificationQuestions,
      thinking: thinking ?? this.thinking,
      toolCall: toolCall ?? this.toolCall,
      convertedFilePath: convertedFilePath ?? this.convertedFilePath,
      executionStage: executionStage ?? this.executionStage,
      fileSizeBytes: fileSizeBytes ?? this.fileSizeBytes,
      fileMimeType: fileMimeType ?? this.fileMimeType,
      isStreaming: isStreaming ?? this.isStreaming,
    );
  }

  bool get isUser => sender.toUpperCase() == 'USER';
  bool get isAssistant => sender.toUpperCase() == 'ASSISTANT';
  bool get isSystem => sender.toUpperCase() == 'SYSTEM';

  factory AiMessageModel.fromJson(Map<String, dynamic> json) {
    List<PageCitationModel> parsedCitations = [];
    if (json['citations'] is List) {
      parsedCitations = (json['citations'] as List)
          .whereType<Map<String, dynamic>>()
          .map((c) => PageCitationModel.fromJson(c))
          .toList();
    }

    List<Map<String, dynamic>>? steps;
    if (json['workflowSteps'] is List) {
      steps = (json['workflowSteps'] as List)
          .whereType<Map<String, dynamic>>()
          .toList();
    }

    List<String>? clarifications;
    if (json['clarificationQuestions'] is List) {
      clarifications = (json['clarificationQuestions'] as List)
          .map((q) => q.toString())
          .toList();
    }

    return AiMessageModel(
      id: json['id'] as String? ?? '',
      conversationId:
          json['conversationId'] as String? ??
          json['conversation_id'] as String? ??
          '',
      sender: json['sender'] as String? ?? 'USER',
      content: json['content'] as String? ?? '',
      citations: parsedCitations,
      tokensUsed: (json['tokensUsed'] ?? json['tokens_used']) as int?,
      modelName: (json['modelName'] ?? json['model_name']) as String?,
      status: json['status'] as String? ?? 'COMPLETED',
      createdAt: json['createdAt'] != null
          ? DateTime.tryParse(json['createdAt'] as String) ?? DateTime.now()
          : (json['created_at'] != null
                ? DateTime.tryParse(json['created_at'] as String) ??
                      DateTime.now()
                : DateTime.now()),
      recommendation: json['recommendedFeature'] as Map<String, dynamic>?,
      navigationRoute: json['navigationRoute'] as String?,
      workflowSteps: steps,
      clarificationQuestions: clarifications,
      thinking: json['thinking'] as String?,
      toolCall: json['toolCall'] as Map<String, dynamic>?,
    );
  }
}
