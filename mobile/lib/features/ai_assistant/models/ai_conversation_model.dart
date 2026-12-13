import 'ai_message_model.dart';

class AiConversationModel {
  final String id;
  final String title;
  final String? documentId;
  final String? documentTitle;
  final String? documentFileName;
  final int messageCount;
  final DateTime createdAt;
  final DateTime updatedAt;
  final List<AiMessageModel> messages;

  const AiConversationModel({
    required this.id,
    required this.title,
    this.documentId,
    this.documentTitle,
    this.documentFileName,
    this.messageCount = 0,
    required this.createdAt,
    required this.updatedAt,
    this.messages = const [],
  });

  AiConversationModel copyWith({
    String? id,
    String? title,
    String? documentId,
    String? documentTitle,
    String? documentFileName,
    int? messageCount,
    DateTime? createdAt,
    DateTime? updatedAt,
    List<AiMessageModel>? messages,
  }) {
    return AiConversationModel(
      id: id ?? this.id,
      title: title ?? this.title,
      documentId: documentId ?? this.documentId,
      documentTitle: documentTitle ?? this.documentTitle,
      documentFileName: documentFileName ?? this.documentFileName,
      messageCount: messageCount ?? this.messageCount,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      messages: messages ?? this.messages,
    );
  }

  factory AiConversationModel.fromJson(Map<String, dynamic> json) {
    final doc = json['document'] as Map<String, dynamic>?;
    final count = json['_count'] as Map<String, dynamic>?;

    List<AiMessageModel> parsedMessages = [];
    if (json['messages'] is List) {
      parsedMessages = (json['messages'] as List)
          .whereType<Map<String, dynamic>>()
          .map((m) => AiMessageModel.fromJson(m))
          .toList();
    }

    return AiConversationModel(
      id: json['id'] as String? ?? '',
      title: json['title'] as String? ?? 'New Conversation',
      documentId:
          json['documentId'] as String? ?? json['document_id'] as String?,
      documentTitle: doc?['title'] as String?,
      documentFileName:
          doc?['fileName'] as String? ?? doc?['file_name'] as String?,
      messageCount: count?['messages'] as int? ?? parsedMessages.length,
      createdAt: json['createdAt'] != null
          ? DateTime.tryParse(json['createdAt'] as String) ?? DateTime.now()
          : (json['created_at'] != null
                ? DateTime.tryParse(json['created_at'] as String) ??
                      DateTime.now()
                : DateTime.now()),
      updatedAt: json['updatedAt'] != null
          ? DateTime.tryParse(json['updatedAt'] as String) ?? DateTime.now()
          : (json['updated_at'] != null
                ? DateTime.tryParse(json['updated_at'] as String) ??
                      DateTime.now()
                : DateTime.now()),
      messages: parsedMessages,
    );
  }
}
