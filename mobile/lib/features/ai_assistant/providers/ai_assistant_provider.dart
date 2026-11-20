import 'package:flutter/foundation.dart';

import '../models/ai_conversation_model.dart';
import '../models/ai_message_model.dart';
import '../models/assistant_usage_model.dart';
import '../services/ai_api_service.dart';
import '../services/speech_recognition_service.dart';

class AiAssistantProvider extends ChangeNotifier {
  List<AiConversationModel> _conversations = [];
  AiConversationModel? _currentConversation;
  List<AiMessageModel> _messages = [];

  // Attached document metadata (can be from Local Vault or Cloud Vault)
  String? _attachedDocumentId;
  String? _attachedDocumentTitle;
  bool _attachedDocumentIsLocal = false;
  String? _attachedDocumentLocalPath;
  int? _attachedDocumentSizeBytes;
  String? _attachedDocumentMimeType;

  bool _isLoading = false;
  bool _isSending = false;
  String? _errorMessage;
  String? _pendingNotice;

  // Phase 2: Usage limits & quota tracking
  AssistantUsageModel? _usage;
  UsageLimitReachedException? _quotaLimitError;

  // Phase 2: Speech Recognition
  final SpeechRecognitionService _speechService = SpeechRecognitionService();
  bool _isListening = false;
  String _selectedLocale = 'en_US';
  int _lastVoiceDurationSeconds = 0;

  // Getters
  List<AiConversationModel> get conversations => _conversations;
  AiConversationModel? get currentConversation => _currentConversation;
  List<AiMessageModel> get messages => _messages;

  String? get attachedDocumentId => _attachedDocumentId;
  String? get attachedDocumentTitle => _attachedDocumentTitle;
  bool get attachedDocumentIsLocal => _attachedDocumentIsLocal;
  String? get attachedDocumentLocalPath => _attachedDocumentLocalPath;
  bool get hasAttachedDocument =>
      _attachedDocumentTitle != null && _attachedDocumentTitle!.isNotEmpty;

  bool get isLoading => _isLoading;
  bool get isSending => _isSending;
  String? get errorMessage => _errorMessage;
  String? get pendingNotice => _pendingNotice;

  AssistantUsageModel? get usage => _usage;
  UsageLimitReachedException? get quotaLimitError => _quotaLimitError;
  bool get isLimitReached =>
      _quotaLimitError != null || (_usage != null && _usage!.messageLimitReached);
  bool get isVoiceLimitReached =>
      _usage != null && _usage!.voiceLimitReached;

  bool get isListening => _isListening;
  String get selectedLocale => _selectedLocale;
  int get lastVoiceDurationSeconds => _lastVoiceDurationSeconds;

  void clearError() {
    _errorMessage = null;
    notifyListeners();
  }

  void clearPendingNotice() {
    _pendingNotice = null;
    notifyListeners();
  }

  void clearQuotaError() {
    _quotaLimitError = null;
    notifyListeners();
  }

  /// Clears in-memory AI chat conversations, messages, and quota telemetry on logout
  void clear() {
    _conversations = [];
    _currentConversation = null;
    _messages = [];
    _attachedDocumentId = null;
    _attachedDocumentTitle = null;
    _attachedDocumentIsLocal = false;
    _attachedDocumentLocalPath = null;
    _attachedDocumentSizeBytes = null;
    _attachedDocumentMimeType = null;
    _isLoading = false;
    _isSending = false;
    _errorMessage = null;
    _pendingNotice = null;
    _usage = null;
    _quotaLimitError = null;
    _isListening = false;
    _lastVoiceDurationSeconds = 0;
    notifyListeners();
  }

  void setLocale(String locale) {
    _selectedLocale = locale;
    _speechService.setLocale(locale);
    notifyListeners();
  }

  /// Attaches a document from either Local Vault or Cloud Vault
  void attachDocument({
    required String title,
    String? id,
    bool isLocal = false,
    String? localPath,
    int? sizeBytes,
    String? mimeType,
  }) {
    _attachedDocumentTitle = title;
    _attachedDocumentId = id;
    _attachedDocumentIsLocal = isLocal;
    _attachedDocumentLocalPath = localPath;
    _attachedDocumentSizeBytes = sizeBytes;
    _attachedDocumentMimeType = mimeType;
    notifyListeners();
  }

  /// Removes the currently attached document
  void detachDocument() {
    _attachedDocumentTitle = null;
    _attachedDocumentId = null;
    _attachedDocumentIsLocal = false;
    _attachedDocumentLocalPath = null;
    _attachedDocumentSizeBytes = null;
    _attachedDocumentMimeType = null;
    notifyListeners();
  }

  /// Fetches real-time quota and plan usage from backend
  Future<void> loadUsage() async {
    try {
      final usageModel = await AiApiService.getUsage();
      _usage = usageModel;
      notifyListeners();
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[AiAssistantProvider] Failed to load usage: $e');
      }
      // If network fails, default to initial free plan if null
      _usage ??= AssistantUsageModel.initialFree();
      notifyListeners();
    }
  }

  /// Loads all past conversations for the user
  Future<void> loadConversations() async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      _conversations = await AiApiService.getConversations();
    } catch (e) {
      _errorMessage = e.toString().replaceFirst('Exception: ', '');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Selects an existing conversation and loads its message history
  Future<void> selectConversation(String conversationId) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final conv = await AiApiService.getConversation(conversationId);
      _currentConversation = conv;
      _messages = List.from(conv.messages);

      // Auto-populate attached document if conversation was tied to one
      if (conv.documentId != null) {
        _attachedDocumentId = conv.documentId;
        _attachedDocumentTitle = conv.documentTitle ?? conv.documentFileName;
        _attachedDocumentIsLocal = false;
      }
    } catch (e) {
      _errorMessage = e.toString().replaceFirst('Exception: ', '');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Starts a fresh conversation, optionally pre-binding a document
  Future<void> startNewConversation({
    String? documentId,
    String? documentTitle,
    bool isLocal = false,
    String? localPath,
  }) async {
    _currentConversation = null;
    _messages = [];
    _errorMessage = null;
    _pendingNotice = null;
    _quotaLimitError = null;

    if (documentTitle != null) {
      _attachedDocumentId = documentId;
      _attachedDocumentTitle = documentTitle;
      _attachedDocumentIsLocal = isLocal;
      _attachedDocumentLocalPath = localPath;
    }

    notifyListeners();
  }

  // ==================== VOICE RECOGNITION ====================

  /// Starts voice recording with explicit permission check
  Future<bool> startVoiceRecording({
    required Function(String words, bool isFinal) onResult,
    Function(String error)? onError,
  }) async {
    if (isVoiceLimitReached) {
      final err = UsageLimitReachedException(
        message: 'Daily voice input limit reached. Upgrade to Pro for 60 minutes/day.',
        limitType: 'VOICE_MINUTES',
        used: _usage?.voiceMinutesUsed ?? 5.0,
        limit: _usage?.dailyVoiceMinutes ?? 5.0,
      );
      _quotaLimitError = err;
      onError?.call(err.message);
      notifyListeners();
      return false;
    }

    final success = await _speechService.startListening(
      onResult: (words, isFinal) {
        onResult(words, isFinal);
      },
      localeId: _selectedLocale,
      onError: (err) {
        _isListening = false;
        notifyListeners();
        onError?.call(err);
      },
      onStatus: (status) {
        if (status == 'notListening' || status == 'done') {
          _isListening = false;
          notifyListeners();
        }
      },
    );

    _isListening = success;
    notifyListeners();
    return success;
  }

  /// Stops voice recording and returns elapsed seconds
  Future<int> stopVoiceRecording() async {
    final seconds = await _speechService.stopListening();
    _lastVoiceDurationSeconds = seconds;
    _isListening = false;
    notifyListeners();
    return seconds;
  }

  /// Cancels voice recording without saving duration
  Future<void> cancelVoiceRecording() async {
    await _speechService.cancelListening();
    _lastVoiceDurationSeconds = 0;
    _isListening = false;
    notifyListeners();
  }

  // ==================== SEND MESSAGE & RECOMMENDATIONS ====================

  /// Sends a message inside the active conversation with full quota checking and recommendation support
  Future<void> sendMessage(
    String text, {
    int? voiceDurationSeconds,
    String? inputType,
  }) async {
    final cleanText = text.trim();
    if (cleanText.isEmpty || _isSending) return;

    // Check client-side quota guard
    if (_usage != null && _usage!.messageLimitReached) {
      _quotaLimitError = UsageLimitReachedException(
        message: 'Daily AI message quota exceeded (${_usage!.messagesUsed}/${_usage!.dailyMessageLimit}). Upgrade to Pro for 200 messages/day.',
        limitType: 'MESSAGES',
        used: _usage!.messagesUsed,
        limit: _usage!.dailyMessageLimit,
        resetAt: _usage!.resetAt,
        upgradeAvailable: _usage!.upgradeAvailable,
      );
      notifyListeners();
      return;
    }

    _isSending = true;
    _errorMessage = null;
    _pendingNotice = null;
    _quotaLimitError = null;

    final userMsg = AiMessageModel(
      id: 'local_${DateTime.now().millisecondsSinceEpoch}',
      conversationId: _currentConversation?.id ?? '',
      sender: 'USER',
      content: cleanText,
      createdAt: DateTime.now(),
    );
    _messages.add(userMsg);
    notifyListeners();

    try {
      // Prepare document context if attached
      Map<String, dynamic>? docContext;
      if (hasAttachedDocument) {
        docContext = {
          'id': _attachedDocumentId,
          'fileName': _attachedDocumentTitle,
          'mimeType': _attachedDocumentMimeType ?? 'application/pdf',
          'sizeBytes': _attachedDocumentSizeBytes ?? 1024,
        };
      }

      // Invoke Smart Feature Recommendation & Agent backend
      final data = await AiApiService.sendAssistantChat(
        message: cleanText,
        conversationId: _currentConversation?.id,
        documentContext: docContext,
        voiceDurationSeconds: voiceDurationSeconds ?? _lastVoiceDurationSeconds,
        inputType: inputType ??
            ((voiceDurationSeconds ?? _lastVoiceDurationSeconds) > 0
                ? 'voice'
                : 'text'),
        language: _selectedLocale,
      );

      _lastVoiceDurationSeconds = 0;

      // Extract conversation ID if newly assigned
      final convId = data['conversationId'] as String?;
      if (_currentConversation == null && convId != null) {
        _currentConversation = AiConversationModel(
          id: convId,
          title: cleanText.length > 40
              ? '${cleanText.substring(0, 37)}...'
              : cleanText,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        );
      }

      // Extract updated usage
      if (data['usage'] is Map<String, dynamic>) {
        final usageMap = data['usage'] as Map<String, dynamic>;
        _usage = AssistantUsageModel(
          plan: usageMap['plan'] as String? ?? (_usage?.plan ?? 'FREE'),
          tierName: _usage?.tierName ?? 'Free Tier',
          date: _usage?.date ?? '',
          messagesUsed: (usageMap['messagesUsed'] as num?)?.toInt() ??
              ((_usage?.messagesUsed ?? 0) + 1),
          messagesRemaining:
              (usageMap['messagesRemaining'] as num?)?.toInt() ??
                  ((_usage?.messagesRemaining ?? 20) - 1),
          dailyMessageLimit:
              (usageMap['dailyMessageLimit'] as num?)?.toInt() ?? 20,
          messageLimitReached:
              ((usageMap['messagesRemaining'] as num?)?.toInt() ?? 1) <= 0,
          voiceMinutesUsed:
              (usageMap['voiceMinutesUsed'] as num?)?.toDouble() ??
                  (_usage?.voiceMinutesUsed ?? 0.0),
          voiceMinutesRemaining:
              (usageMap['voiceMinutesRemaining'] as num?)?.toDouble() ??
                  (_usage?.voiceMinutesRemaining ?? 5.0),
          dailyVoiceMinutes:
              (usageMap['dailyVoiceMinutes'] as num?)?.toDouble() ?? 5.0,
          voiceLimitReached:
              ((usageMap['voiceMinutesRemaining'] as num?)?.toDouble() ?? 1.0) <=
                  0.0,
          recommendationsUsed: _usage?.recommendationsUsed ?? 0,
          dailyRecommendations: _usage?.dailyRecommendations ?? 20,
          summariesUsed: _usage?.summariesUsed ?? 0,
          dailySummaries: _usage?.dailySummaries ?? 3,
          workflowsUsed: _usage?.workflowsUsed ?? 0,
          dailyWorkflows: _usage?.dailyWorkflows ?? 2,
          resetAt: usageMap['resetAt'] != null
              ? (DateTime.tryParse(usageMap['resetAt'].toString()) ??
                  DateTime.now().add(const Duration(hours: 12)))
              : DateTime.now().add(const Duration(hours: 12)),
          upgradeAvailable: usageMap['upgradeAvailable'] as bool? ?? true,
        );
      } else {
        // Increment locally if not returned
        if (_usage != null) {
          _usage = AssistantUsageModel(
            plan: _usage!.plan,
            tierName: _usage!.tierName,
            date: _usage!.date,
            messagesUsed: _usage!.messagesUsed + 1,
            messagesRemaining: (_usage!.messagesRemaining - 1).clamp(0, 9999),
            dailyMessageLimit: _usage!.dailyMessageLimit,
            messageLimitReached: _usage!.messagesRemaining - 1 <= 0,
            voiceMinutesUsed: _usage!.voiceMinutesUsed,
            voiceMinutesRemaining: _usage!.voiceMinutesRemaining,
            dailyVoiceMinutes: _usage!.dailyVoiceMinutes,
            voiceLimitReached: _usage!.voiceLimitReached,
            recommendationsUsed: _usage!.recommendationsUsed + 1,
            dailyRecommendations: _usage!.dailyRecommendations,
            summariesUsed: _usage!.summariesUsed,
            dailySummaries: _usage!.dailySummaries,
            workflowsUsed: _usage!.workflowsUsed,
            dailyWorkflows: _usage!.dailyWorkflows,
            resetAt: _usage!.resetAt,
            upgradeAvailable: _usage!.upgradeAvailable,
          );
        }
      }

      // Add assistant response
      final assistantMsg = AiMessageModel(
        id: 'msg_${DateTime.now().millisecondsSinceEpoch}',
        conversationId: convId ?? _currentConversation?.id ?? '',
        sender: 'ASSISTANT',
        content: data['message'] as String? ?? 'Here is what I found for you.',
        recommendation: data['recommendedFeature'] as Map<String, dynamic>?,
        navigationRoute: data['navigationRoute'] as String?,
        workflowSteps: (data['workflowSteps'] as List<dynamic>?)
            ?.whereType<Map<String, dynamic>>()
            .toList(),
        clarificationQuestions: (data['clarificationQuestions'] as List<dynamic>?)
            ?.map((e) => e.toString())
            .toList(),
        createdAt: DateTime.now(),
      );

      _messages.add(assistantMsg);
    } on UsageLimitReachedException catch (e) {
      _quotaLimitError = e;
      _lastVoiceDurationSeconds = 0;

      // Add friendly assistant message explaining limit reached
      _messages.add(
        AiMessageModel(
          id: 'quota_reached_${DateTime.now().millisecondsSinceEpoch}',
          conversationId: _currentConversation?.id ?? '',
          sender: 'ASSISTANT',
          content: '⚠️ ${e.message}\n\nYou can upgrade to Vertex Pro to unlock higher limits, voice recognition up to 60 minutes/day, and unlimited history.',
          navigationRoute: '/subscription/upgrade',
          createdAt: DateTime.now(),
        ),
      );
    } catch (e) {
      _lastVoiceDurationSeconds = 0;
      _errorMessage = e.toString().replaceFirst('Exception: ', '');
    } finally {
      _isSending = false;
      notifyListeners();
    }
  }

  /// Deletes a conversation
  Future<void> deleteConversation(String conversationId) async {
    try {
      await AiApiService.deleteConversation(conversationId);
      _conversations.removeWhere((c) => c.id == conversationId);

      if (_currentConversation?.id == conversationId) {
        _currentConversation = null;
        _messages = [];
      }
      notifyListeners();
    } catch (e) {
      _errorMessage = e.toString().replaceFirst('Exception: ', '');
      notifyListeners();
    }
  }

  /// Explicitly requests indexing/ingestion of a document for AI chat
  Future<bool> ingestDocument(String documentId) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      await AiApiService.ingestDocument(documentId);
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceFirst('Exception: ', '');
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }
}
