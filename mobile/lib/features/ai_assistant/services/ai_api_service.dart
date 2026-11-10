import '../../../core/constants/api_endpoints.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_exceptions.dart';
import '../models/ai_conversation_model.dart';
import '../models/ai_message_model.dart';
import '../models/assistant_usage_model.dart';

class AiApiService {
  /// Fetches the user's active AI plan, daily consumption, and remaining limits
  static Future<AssistantUsageModel> getUsage() async {
    final response = await ApiClient.get(
      ApiEndpoints.assistantUsage,
      requiresAuth: true,
    );

    final data = response['data'] as Map<String, dynamic>;
    return AssistantUsageModel.fromJson(data);
  }

  /// Sends a natural language query or voice input to the Vertex AI Assistant
  static Future<Map<String, dynamic>> sendAssistantChat({
    required String message,
    String? conversationId,
    Map<String, dynamic>? documentContext,
    int? voiceDurationSeconds,
    String inputType = 'text',
    String? language,
  }) async {
    final body = <String, dynamic>{
      'message': message,
      'inputType': inputType,
    };
    if (conversationId != null) body['conversationId'] = conversationId;
    if (documentContext != null) body['documentContext'] = documentContext;
    if (voiceDurationSeconds != null && voiceDurationSeconds > 0) {
      body['voiceDurationSeconds'] = voiceDurationSeconds;
    }
    if (language != null) body['language'] = language;

    try {
      final response = await ApiClient.post(
        ApiEndpoints.assistantChat,
        body: body,
        requiresAuth: true,
      );

      final data = response['data'] as Map<String, dynamic>;
      return data;
    } on ApiException catch (e) {
      if (e.statusCode == 429) {
        throw UsageLimitReachedException.fromApiException(e);
      }
      rethrow;
    }
  }

  /// Lists verified available tools and recommendations
  static Future<List<dynamic>> getFeatures({
    String? query,
    String? category,
    String? status,
  }) async {
    final queryParams = <String>[];
    if (query != null && query.isNotEmpty) queryParams.add('query=${Uri.encodeComponent(query)}');
    if (category != null && category.isNotEmpty) queryParams.add('category=${Uri.encodeComponent(category)}');
    if (status != null && status.isNotEmpty) queryParams.add('status=${Uri.encodeComponent(status)}');

    final endpoint = queryParams.isEmpty
        ? ApiEndpoints.assistantFeatures
        : '${ApiEndpoints.assistantFeatures}?${queryParams.join('&')}';

    final response = await ApiClient.get(
      endpoint,
      requiresAuth: true,
    );

    return (response['data'] as List<dynamic>?) ?? [];
  }

  /// Creates a new conversation, optionally bound to a document
  static Future<AiConversationModel> createConversation({
    String? documentId,
    String? title,
  }) async {
    final body = <String, dynamic>{};
    if (documentId != null) body['documentId'] = documentId;
    if (title != null && title.trim().isNotEmpty) body['title'] = title.trim();

    final response = await ApiClient.post(
      ApiEndpoints.aiConversations,
      body: body,
      requiresAuth: true,
    );

    final data = response['data'] as Map<String, dynamic>;
    return AiConversationModel.fromJson(data);
  }

  /// Lists all conversations owned by the active user
  static Future<List<AiConversationModel>> getConversations() async {
    final response = await ApiClient.get(
      ApiEndpoints.aiConversations,
      requiresAuth: true,
    );

    final list = response['data'] as List<dynamic>? ?? [];
    return list
        .whereType<Map<String, dynamic>>()
        .map((item) => AiConversationModel.fromJson(item))
        .toList();
  }

  /// Retrieves a specific conversation with all historical messages and citations
  static Future<AiConversationModel> getConversation(String id) async {
    final response = await ApiClient.get(
      ApiEndpoints.aiConversation(id),
      requiresAuth: true,
    );

    final data = response['data'] as Map<String, dynamic>;
    return AiConversationModel.fromJson(data);
  }

  /// Permanently deletes a conversation
  static Future<void> deleteConversation(String id) async {
    await ApiClient.delete(
      ApiEndpoints.aiConversation(id),
      requiresAuth: true,
    );
  }

  /// Posts a user message and returns the persisted user message and AI pending response
  static Future<Map<String, dynamic>> sendMessage(
    String conversationId,
    String content,
  ) async {
    final response = await ApiClient.post(
      ApiEndpoints.aiMessages(conversationId),
      body: {'content': content},
      requiresAuth: true,
    );

    final data = response['data'] as Map<String, dynamic>;
    final userMessageJson = data['userMessage'] as Map<String, dynamic>;

    AiMessageModel? assistantMessage;
    if (data['assistantMessage'] != null && data['assistantMessage'] is Map) {
      assistantMessage = AiMessageModel.fromJson(
        data['assistantMessage'] as Map<String, dynamic>,
      );
    }

    return {
      'userMessage': AiMessageModel.fromJson(userMessageJson),
      'assistantMessage': assistantMessage,
      'aiStatus': data['aiStatus'] as String? ?? 'PENDING_AI_SERVICE',
      'message': data['message'] as String? ?? '',
    };
  }

  /// Queries the status of an asynchronous background AI job
  static Future<Map<String, dynamic>> getJobStatus(String jobId) async {
    final response = await ApiClient.get(
      ApiEndpoints.aiJob(jobId),
      requiresAuth: true,
    );
    return response['data'] as Map<String, dynamic>;
  }

  /// Triggers document ingestion and indexing for AI Q&A
  static Future<Map<String, dynamic>> ingestDocument(String documentId) async {
    final response = await ApiClient.post(
      ApiEndpoints.aiIngestDocument(documentId),
      requiresAuth: true,
    );
    return response['data'] as Map<String, dynamic>;
  }
}
