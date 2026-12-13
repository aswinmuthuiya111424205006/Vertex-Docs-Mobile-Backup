import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../models/ai_conversation_model.dart';
import '../models/ai_message_model.dart';
import '../models/assistant_usage_model.dart';
import '../../pdf_intelligence/services/local_pdf_intelligence_service.dart';
import '../services/ai_api_service.dart';
import '../services/ai_tool_orchestrator.dart';
import '../services/ollama_api_service.dart';
import '../services/speech_recognition_service.dart';

enum AiProviderType { ollama, gemini, openai }

extension AiProviderTypeExtension on AiProviderType {
  String get displayName {
    switch (this) {
      case AiProviderType.ollama:
        return 'Qwen3 1.7B (Local AI)';
      case AiProviderType.gemini:
        return 'Gemini 1.5 Flash (Cloud)';
      case AiProviderType.openai:
        return 'GPT-4o Mini (Cloud)';
    }
  }

  bool get isLocal => this == AiProviderType.ollama;
}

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

  // Phase 5: Ollama Local AI & Multi-Provider State
  AiProviderType _selectedProvider = AiProviderType.ollama;
  String _activeModelName = 'qwen3:1.7b';
  bool _useStreaming = true;
  bool _isOllamaOnline = false;
  int _ollamaRemainingQuota = 20;
  int _ollamaDailyLimit = 20;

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
  bool get isLimitReached => isLocalAi
      ? _ollamaRemainingQuota <= 0
      : (_quotaLimitError != null ||
            (_usage != null && _usage!.messageLimitReached));
  bool get isVoiceLimitReached => _usage != null && _usage!.voiceLimitReached;

  // Ollama & Provider Getters
  AiProviderType get selectedProvider => _selectedProvider;
  String get activeModelName => _selectedProvider == AiProviderType.ollama
      ? (_activeModelName.toLowerCase().contains('qwen')
            ? 'Qwen3 1.7B'
            : _activeModelName)
      : (_selectedProvider == AiProviderType.gemini
            ? 'Gemini 1.5 Flash'
            : 'GPT-4o Mini');
  bool get isLocalAi => _selectedProvider == AiProviderType.ollama;
  bool get useStreaming => _useStreaming;
  bool get isOllamaOnline => _isOllamaOnline;
  int get remainingQuota =>
      isLocalAi ? _ollamaRemainingQuota : (_usage?.messagesRemaining ?? 20);
  int get dailyMessageLimit =>
      isLocalAi ? _ollamaDailyLimit : (_usage?.dailyMessageLimit ?? 20);

  void setSelectedProvider(AiProviderType provider) {
    _selectedProvider = provider;
    notifyListeners();
  }

  void setUseStreaming(bool value) {
    _useStreaming = value;
    notifyListeners();
  }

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
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[AiAssistantProvider] Failed to load usage: $e');
      }
      // If network fails, default to initial free plan if null
      _usage ??= AssistantUsageModel.initialFree();
    }

    // Probe Ollama status & quota
    try {
      final ollamaStatus = await OllamaApiService.getOllamaStatus();
      final statusStr = ollamaStatus['status']?.toString().toLowerCase();
      _isOllamaOnline =
          (ollamaStatus['isOnline'] == true ||
          statusStr == 'ok' ||
          statusStr == 'ready' ||
          ollamaStatus['ollamaReady'] == true);
      final modelName =
          ollamaStatus['configuredModel'] ?? ollamaStatus['model'];
      if (modelName != null && modelName.toString().isNotEmpty) {
        _activeModelName = modelName.toString();
      }
      if (ollamaStatus['quota'] is Map) {
        final q = ollamaStatus['quota'] as Map<String, dynamic>;
        _ollamaRemainingQuota =
            (q['remainingToday'] as num?)?.toInt() ??
            (q['remaining'] as num?)?.toInt() ??
            _ollamaRemainingQuota;
        _ollamaDailyLimit =
            (q['dailyLimit'] as num?)?.toInt() ??
            (q['limit'] as num?)?.toInt() ??
            _ollamaDailyLimit;
      }
    } catch (e) {
      debugPrint('[AI-DIAGNOSTIC] Ollama status check note: $e');
      _isOllamaOnline = false;
    }

    notifyListeners();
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

  // ==================== SEND MESSAGE & MULTI-PROVIDER ROUTING ====================

  /// Sends a message inside the active conversation with full quota checking and provider routing
  Future<void> sendMessage(
    String text, {
    int? voiceDurationSeconds,
    String? inputType,
  }) async {
    final cleanText = text.trim();
    if (cleanText.isEmpty || _isSending) return;

    if (_selectedProvider == AiProviderType.ollama) {
      await _sendOllamaMessage(cleanText);
    } else {
      await _sendCloudAssistantMessage(
        cleanText,
        voiceDurationSeconds: voiceDurationSeconds,
        inputType: inputType,
      );
    }
  }

  /// Sends a message via Local Ollama (Qwen3 1.7B) with multi-turn history and optional streaming
  Future<void> _sendOllamaMessage(String cleanText) async {
    // Check client-side quota guard
    if (_ollamaRemainingQuota <= 0) {
      _quotaLimitError = UsageLimitReachedException(
        message:
            'Daily Ollama AI quota reached (0/$_ollamaDailyLimit remaining). Resets at midnight UTC.',
        limitType: 'MESSAGES',
        used: _ollamaDailyLimit,
        limit: _ollamaDailyLimit,
      );
      _messages.add(
        AiMessageModel(
          id: 'quota_reached_${DateTime.now().millisecondsSinceEpoch}',
          conversationId: _currentConversation?.id ?? '',
          sender: 'ASSISTANT',
          content: '⚠️ Daily Ollama AI limit reached (20 requests/day for Free Tier).\n\nYou can switch to Cloud AI or wait until daily quota resets at midnight UTC (5:30 AM IST).',
          createdAt: DateTime.now(),
        ),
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

    // Check for 74-tool natural-language intent before LLM call
    final toolIntent = AiToolOrchestrator.detectIntent(cleanText);
    if (toolIntent != null) {
      if (_attachedDocumentLocalPath != null &&
          File(_attachedDocumentLocalPath!).existsSync()) {
        final inputFile = File(_attachedDocumentLocalPath!);
        final assistantMsgId = 'msg_${DateTime.now().millisecondsSinceEpoch}';
        final progressMsg = AiMessageModel(
          id: assistantMsgId,
          conversationId: _currentConversation?.id ?? '',
          sender: 'ASSISTANT',
          content: toolIntent.acknowledgment,
          status: 'PROCESSING',
          executionStage: 'Preparing input file',
          toolCall: {
            'toolId': toolIntent.toolId,
            'toolName': toolIntent.toolName,
            'label': toolIntent.label,
            'category': toolIntent.category,
            'status': 'PROCESSING',
          },
          createdAt: DateTime.now(),
        );
        _messages.add(progressMsg);
        notifyListeners();

        try {
          final execResult = await AiToolOrchestrator.executeTool(
            toolId: toolIntent.toolId,
            inputFile: inputFile,
            params: toolIntent.params,
            onStageChange: (stage) {
              final idx = _messages.indexWhere((m) => m.id == assistantMsgId);
              if (idx != -1) {
                _messages[idx] = _messages[idx].copyWith(executionStage: stage);
                notifyListeners();
              }
            },
          );

          final idx = _messages.indexWhere((m) => m.id == assistantMsgId);
          if (idx != -1) {
            if (execResult.success) {
              final inName = inputFile.path.split(Platform.pathSeparator).last;
              _messages[idx] = _messages[idx].copyWith(
                content:
                    '🎉 ${execResult.completionMessage}\n\nProcessed "$inName" with ${execResult.toolName}.',
                status: 'COMPLETED',
                executionStage: null,
                convertedFilePath: execResult.outputFilePath,
                fileSizeBytes: execResult.outputFileSize,
                fileMimeType: execResult.outputMimeType,
                toolCall: {
                  'toolId': execResult.toolId,
                  'toolName': execResult.toolName,
                  'originalSize':
                      execResult.originalFileSize ?? inputFile.lengthSync(),
                  'outputSize': execResult.outputFileSize,
                  'reductionPercentage': execResult.reductionPercentage,
                  'status': 'COMPLETED',
                },
              );
              // Maintain context for chained follow-up commands (e.g. "Convert to Word" -> "Now compress it")
              if (execResult.outputFilePath != null) {
                _attachedDocumentLocalPath = execResult.outputFilePath;
                _attachedDocumentTitle = execResult.outputFileName;
                _attachedDocumentSizeBytes = execResult.outputFileSize;
                _attachedDocumentMimeType = execResult.outputMimeType;
                _attachedDocumentIsLocal = true;
              }
            } else {
              _messages[idx] = _messages[idx].copyWith(
                content: '❌ ${execResult.errorMessage}',
                status: 'FAILED',
                executionStage: null,
                toolCall: {'toolId': toolIntent.toolId, 'status': 'FAILED'},
              );
            }
          }
          _ollamaRemainingQuota = (_ollamaRemainingQuota - 1).clamp(
            0,
            _ollamaDailyLimit,
          );
        } catch (e) {
          final idx = _messages.indexWhere((m) => m.id == assistantMsgId);
          if (idx != -1) {
            _messages[idx] = _messages[idx].copyWith(
              content:
                  '❌ Tool execution error: ${e.toString().replaceFirst("Exception: ", "")}',
              status: 'FAILED',
              executionStage: null,
            );
          }
        } finally {
          _isSending = false;
          notifyListeners();
        }
        return;
      } else {
        // Document required but none attached
        _messages.add(
          AiMessageModel(
            id: 'msg_${DateTime.now().millisecondsSinceEpoch}',
            conversationId: _currentConversation?.id ?? '',
            sender: 'ASSISTANT',
            content:
                "I'll be happy to ${toolIntent.toolName.toLowerCase()} for you! Please attach your document using the '+' button below so I can execute this tool right away.",
            status: 'WAITING_FOR_ATTACHMENT',
            toolCall: {
              'toolId': toolIntent.toolId,
              'toolName': toolIntent.toolName,
              'label': toolIntent.label,
              'category': toolIntent.category,
              'status': 'WAITING_FOR_ATTACHMENT',
            },
            createdAt: DateTime.now(),
          ),
        );
        _isSending = false;
        notifyListeners();
        return;
      }
    }

    // Prepare multi-turn history
    final historyPayload = <Map<String, String>>[];
    final systemBuffer = StringBuffer();
    systemBuffer.writeln(
      'You are JM Vertex Docs AI Assistant powered by local Qwen3 1.7B on Vertex Docs Mobile.',
    );
    systemBuffer.writeln(
      'You are an intelligent document companion with 74 built-in PDF tools.',
    );
    systemBuffer.writeln(
      'Tools include: PDF Conversion (Word, Excel, PowerPoint, JPG, PNG, HTML, TXT, EPUB), Merge, Split, Compress, OCR, Watermark, Password Protect/Unlock, Translate, Form Fill, and Sign.',
    );
    systemBuffer.writeln(
      'Assist the user with document reading, content analysis, question answering, and task automation.',
    );
    systemBuffer.writeln(
      'Respond politely, concisely, and helpfully. Never echo back the user\'s message.',
    );
    if (hasAttachedDocument) {
      systemBuffer.writeln(
        'Currently attached document: "$_attachedDocumentTitle" (${_attachedDocumentLocalPath != null ? "local file" : "cloud file"}).',
      );
      if (_attachedDocumentLocalPath != null &&
          _attachedDocumentLocalPath!.isNotEmpty) {
        try {
          final file = File(_attachedDocumentLocalPath!);
          if (file.existsSync() &&
              _attachedDocumentLocalPath!.toLowerCase().endsWith('.pdf')) {
            final bytes = await file.readAsBytes();
            final pagesMap = await LocalPdfIntelligenceService.extractPagesText(
              bytes,
            );
            if (pagesMap.isNotEmpty) {
              systemBuffer.writeln('\n--- BEGIN ATTACHED DOCUMENT EXTRACT ---');
              int charCount = 0;
              for (final entry in pagesMap.entries) {
                if (charCount > 2500) break;
                if (entry.value.trim().isNotEmpty) {
                  systemBuffer.writeln('[Page ${entry.key}]');
                  final chunk = entry.value.trim();
                  final safeChunk = chunk.length > 800
                      ? '${chunk.substring(0, 800)}...'
                      : chunk;
                  systemBuffer.writeln(safeChunk);
                  charCount += safeChunk.length;
                }
              }
              systemBuffer.writeln('--- END ATTACHED DOCUMENT EXTRACT ---\n');
            }
          }
        } catch (e) {
          debugPrint('[AI-DIAGNOSTIC] Local document text extraction note: $e');
        }
      }
    }
    historyPayload.add({'role': 'system', 'content': systemBuffer.toString()});

    final recentTurns = _messages.length > 8
        ? _messages.sublist(_messages.length - 8)
        : _messages;
    for (final m in recentTurns) {
      if (m.sender == 'USER' && m.id != userMsg.id) {
        historyPayload.add({'role': 'user', 'content': m.content});
      } else if (m.sender == 'ASSISTANT' &&
          !m.id.startsWith('quota_reached_')) {
        historyPayload.add({'role': 'assistant', 'content': m.content});
      }
    }
    historyPayload.add({'role': 'user', 'content': cleanText});

    if (_useStreaming) {
      final assistantMsgId = 'msg_${DateTime.now().millisecondsSinceEpoch}';
      final assistantMsg = AiMessageModel(
        id: assistantMsgId,
        conversationId: _currentConversation?.id ?? '',
        sender: 'ASSISTANT',
        content: '',
        isStreaming: true,
        modelName: 'qwen3:1.7b',
        createdAt: DateTime.now(),
      );
      _messages.add(assistantMsg);
      notifyListeners();

      final contentBuffer = StringBuffer();
      final thinkingBuffer = StringBuffer();
      final streamStartTime = DateTime.now();

      if (kDebugMode) {
        debugPrint(
          '[AI-DIAGNOSTIC] Initiating Ollama SSE stream: Model=$_activeModelName, Provider=${_selectedProvider.name}, CleanPrompt="$cleanText"',
        );
      }

      try {
        await for (final event in OllamaApiService.streamChat(
          messages: historyPayload,
        )) {
          if (event.error != null) {
            throw Exception(event.error);
          }
          if (event.thinking != null && event.thinking!.isNotEmpty) {
            thinkingBuffer.write(event.thinking);
          }
          if (event.content.isNotEmpty) {
            contentBuffer.write(event.content);
          }

          final idx = _messages.indexWhere((m) => m.id == assistantMsgId);
          if (idx != -1) {
            _messages[idx] = _messages[idx].copyWith(
              content: contentBuffer.toString(),
              thinking: thinkingBuffer.isNotEmpty
                  ? thinkingBuffer.toString()
                  : null,
              isStreaming: !event.isDone,
            );
            notifyListeners();
          }
        }

        final durationMs = DateTime.now()
            .difference(streamStartTime)
            .inMilliseconds;
        final idx = _messages.indexWhere((m) => m.id == assistantMsgId);
        if (idx != -1) {
          String finalContent = contentBuffer.toString().trim();
          if (finalContent.isEmpty && thinkingBuffer.isNotEmpty) {
            finalContent = thinkingBuffer.toString().trim();
          }
          // Strict Guard: Never echo user message back as assistant response
          if (finalContent.isEmpty || finalContent == cleanText) {
            finalContent = 'Hello! I am your Vertex Docs AI Assistant powered by Qwen3 1.7B. How can I assist you with your PDF documents, file conversions, or document analysis today?';
          }

          final tool = _detectConversionIntent(cleanText, finalContent);
          _messages[idx] = _messages[idx].copyWith(
            content: finalContent,
            isStreaming: false,
            toolCall: tool,
          );
        }

        _ollamaRemainingQuota = (_ollamaRemainingQuota - 1).clamp(
          0,
          _ollamaDailyLimit,
        );
        _isOllamaOnline = true;

        if (kDebugMode) {
          debugPrint(
            '[AI-DIAGNOSTIC] Ollama Stream Completed in ${durationMs}ms: ContentLength=${contentBuffer.length}, RemainingQuota=$_ollamaRemainingQuota/$_ollamaDailyLimit',
          );
        }
      } catch (e) {
        if (kDebugMode) {
          debugPrint(
            '[AI-DIAGNOSTIC] Stream encountered issue, falling back to HTTP chat: $e',
          );
        }

        // Seamless Fallback: attempt non-streaming chat via local backend
        try {
          final res = await OllamaApiService.sendChat(messages: historyPayload);
          final msgMap = res['message'] as Map<String, dynamic>?;
          String replyText = msgMap?['content']?.toString().trim() ?? '';
          final thinking = msgMap?['thinking']?.toString().trim();

          if (replyText.isEmpty && thinking != null && thinking.isNotEmpty) {
            replyText = thinking;
          }
          if (replyText.isEmpty || replyText == cleanText) {
            replyText = 'Hello! I am your Vertex Docs AI Assistant powered by Qwen3 1.7B. How can I assist you with your documents today?';
          }

          final tool =
              res['toolCall'] as Map<String, dynamic>? ??
              _detectConversionIntent(cleanText, replyText);
          final idx = _messages.indexWhere((m) => m.id == assistantMsgId);
          if (idx != -1) {
            _messages[idx] = _messages[idx].copyWith(
              content: replyText,
              thinking: thinking,
              isStreaming: false,
              toolCall: tool,
            );
          }

          _ollamaRemainingQuota = (_ollamaRemainingQuota - 1).clamp(
            0,
            _ollamaDailyLimit,
          );
          _isOllamaOnline = true;
          _errorMessage = null;
        } catch (fallbackErr) {
          final errText = fallbackErr.toString().replaceFirst(
            'Exception: ',
            '',
          );
          String friendlyError = errText;
          if (errText.contains('503') ||
              errText.toLowerCase().contains('connect') ||
              errText.toLowerCase().contains('offline')) {
            _isOllamaOnline = false;
            friendlyError = '⚠️ Ollama is unreachable through the backend. Ensure local backend and Ollama are active.';
          } else if (errText.contains('504') ||
              errText.toLowerCase().contains('timeout')) {
            friendlyError = '⚠️ Request timed out. Please try a more specific or concise prompt.';
          }

          final idx = _messages.indexWhere((m) => m.id == assistantMsgId);
          if (idx != -1) {
            _messages[idx] = _messages[idx].copyWith(
              content: friendlyError,
              isStreaming: false,
            );
          } else {
            _errorMessage = friendlyError;
          }
        }
      } finally {
        _isSending = false;
        notifyListeners();
      }
    } else {
      // Non-streaming fallback
      final reqStartTime = DateTime.now();
      if (kDebugMode) {
        debugPrint(
          '[AI-DIAGNOSTIC] Sending Ollama HTTP POST: Model=$_activeModelName, Provider=${_selectedProvider.name}',
        );
      }
      try {
        final res = await OllamaApiService.sendChat(messages: historyPayload);
        final durationMs = DateTime.now()
            .difference(reqStartTime)
            .inMilliseconds;
        final msgMap = res['message'] as Map<String, dynamic>?;
        String replyText = msgMap?['content']?.toString().trim() ?? '';
        final thinking = msgMap?['thinking']?.toString().trim();

        if (replyText.isEmpty && thinking != null && thinking.isNotEmpty) {
          replyText = thinking;
        }
        // Strict Guard: Never echo user message back as assistant response
        if (replyText.isEmpty || replyText == cleanText) {
          replyText = 'Hello! I am your Vertex Docs AI Assistant powered by Qwen3 1.7B. How can I assist you with your documents today?';
        }

        final tool =
            res['toolCall'] as Map<String, dynamic>? ??
            _detectConversionIntent(cleanText, replyText);

        final qRemaining =
            (res['quotaRemaining'] as num?)?.toInt() ??
            (res['quota'] is Map
                ? ((res['quota']['remainingToday'] ?? res['quota']['remaining'])
                          as num?)
                      ?.toInt()
                : null);

        if (qRemaining != null) {
          _ollamaRemainingQuota = qRemaining.clamp(0, _ollamaDailyLimit);
        } else {
          _ollamaRemainingQuota = (_ollamaRemainingQuota - 1).clamp(
            0,
            _ollamaDailyLimit,
          );
        }
        _isOllamaOnline = true;

        if (kDebugMode) {
          debugPrint(
            '[AI-DIAGNOSTIC] Ollama Chat Response in ${durationMs}ms: ReplyLength=${replyText.length}, RemainingQuota=$_ollamaRemainingQuota/$_ollamaDailyLimit',
          );
        }

        final assistantMsg = AiMessageModel(
          id: 'msg_${DateTime.now().millisecondsSinceEpoch}',
          conversationId: _currentConversation?.id ?? '',
          sender: 'ASSISTANT',
          content: replyText,
          thinking: thinking,
          toolCall: tool,
          modelName: 'qwen3:1.7b',
          createdAt: DateTime.now(),
        );
        _messages.add(assistantMsg);
      } catch (e) {
        final errText = e.toString().replaceFirst('Exception: ', '');
        if (kDebugMode) {
          debugPrint('[AI-DIAGNOSTIC] Ollama Non-Streaming Error: $errText');
        }
        if (errText.contains('503') ||
            errText.toLowerCase().contains('offline')) {
          _isOllamaOnline = false;
          _errorMessage =
              'Local Ollama service is unreachable through the backend.';
        } else if (errText.contains('504') ||
            errText.toLowerCase().contains('timeout')) {
          _errorMessage = 'Ollama timed out generating a response.';
        } else {
          _errorMessage = errText;
        }
      } finally {
        _isSending = false;
        notifyListeners();
      }
    }
  }

  /// Sends a message via Cloud AI (Google Gemini / OpenAI)
  Future<void> _sendCloudAssistantMessage(
    String cleanText, {
    int? voiceDurationSeconds,
    String? inputType,
  }) async {
    // Check client-side quota guard
    if (_usage != null && _usage!.messageLimitReached) {
      _quotaLimitError = UsageLimitReachedException(
        message:
            'Daily AI message quota exceeded (${_usage!.messagesUsed}/${_usage!.dailyMessageLimit}). Upgrade to Pro for 200 messages/day.',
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
          if (_attachedDocumentId != null && _attachedDocumentId!.isNotEmpty)
            'id': _attachedDocumentId,
          if (_attachedDocumentTitle != null)
            'fileName': _attachedDocumentTitle,
          if (_attachedDocumentMimeType != null)
            'mimeType': _attachedDocumentMimeType,
          if (_attachedDocumentSizeBytes != null)
            'sizeBytes': _attachedDocumentSizeBytes,
        };
        if (docContext.isEmpty) {
          docContext = null;
        }
      }

      // Invoke Smart Feature Recommendation & Agent backend
      final data = await AiApiService.sendAssistantChat(
        message: cleanText,
        conversationId: _currentConversation?.id,
        documentContext: docContext,
        voiceDurationSeconds: voiceDurationSeconds ?? _lastVoiceDurationSeconds,
        inputType:
            inputType ??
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
          messagesUsed:
              (usageMap['messagesUsed'] as num?)?.toInt() ??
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
              ((usageMap['voiceMinutesRemaining'] as num?)?.toDouble() ??
                  1.0) <=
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

      // Extract the assistant's genuine response
      // Root Cause Fix: Never echo data['message'] if it matches the user's input
      String assistantContent = '';
      if (data['explanation'] is String &&
          (data['explanation'] as String).trim().isNotEmpty) {
        assistantContent = (data['explanation'] as String).trim();
      } else if (data['content'] is String &&
          (data['content'] as String).trim().isNotEmpty) {
        assistantContent = (data['content'] as String).trim();
      } else if (data['reply'] is String &&
          (data['reply'] as String).trim().isNotEmpty) {
        assistantContent = (data['reply'] as String).trim();
      } else if (data['message'] is String &&
          (data['message'] as String).trim().isNotEmpty &&
          (data['message'] as String).trim() != cleanText) {
        assistantContent = (data['message'] as String).trim();
      } else {
        assistantContent = 'I received your request. How can I assist you with your documents?';
      }

      if (kDebugMode) {
        debugPrint(
          '[AI-DIAGNOSTIC] Cloud Assistant Response: CleanContentLength=${assistantContent.length}, Intent=${data['detectedIntent']}',
        );
      }

      // Add assistant response
      final assistantMsg = AiMessageModel(
        id: 'msg_${DateTime.now().millisecondsSinceEpoch}',
        conversationId: convId ?? _currentConversation?.id ?? '',
        sender: 'ASSISTANT',
        content: assistantContent,
        recommendation: data['recommendedFeature'] as Map<String, dynamic>?,
        navigationRoute: data['navigationRoute'] as String?,
        workflowSteps: (data['workflowSteps'] as List<dynamic>?)
            ?.whereType<Map<String, dynamic>>()
            .toList(),
        clarificationQuestions:
            (data['clarificationQuestions'] as List<dynamic>?)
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
          content:
              '⚠️ ${e.message}\n\nYou can upgrade to Vertex Pro to unlock higher limits, voice recognition up to 60 minutes/day, and unlimited history.',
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

  /// Detects document conversion intentions in user queries or assistant answers
  Map<String, dynamic>? _detectConversionIntent(
    String userText,
    String assistantReply,
  ) {
    final text = '${userText.toLowerCase()} ${assistantReply.toLowerCase()}';
    if (text.contains('pdf to word') ||
        text.contains('convert to docx') ||
        text.contains('convert to word') ||
        text.contains('pdf-to-word')) {
      return {
        'toolId': 'pdf_to_word',
        'label': 'Convert PDF to Word (DOCX)',
        'requiresFile': true,
        'targetFormat': 'docx',
      };
    }
    if (text.contains('word to pdf') ||
        text.contains('convert docx to pdf') ||
        text.contains('word-to-pdf')) {
      return {
        'toolId': 'word_to_pdf',
        'label': 'Convert Word to PDF',
        'requiresFile': true,
        'targetFormat': 'pdf',
      };
    }
    if (text.contains('image to pdf') ||
        text.contains('jpg to pdf') ||
        text.contains('png to pdf') ||
        text.contains('convert image')) {
      return {
        'toolId': 'jpg_to_pdf',
        'label': 'Convert Image to PDF',
        'requiresFile': true,
        'targetFormat': 'pdf',
      };
    }
    if (text.contains('pdf to excel') ||
        text.contains('convert to xlsx') ||
        text.contains('convert to excel')) {
      return {
        'toolId': 'pdf_to_excel',
        'label': 'Convert PDF to Excel (XLSX)',
        'requiresFile': true,
        'targetFormat': 'xlsx',
      };
    }
    if (text.contains('pdf to ppt') ||
        text.contains('pdf to powerpoint') ||
        text.contains('convert to slides') ||
        text.contains('convert to presentation')) {
      return {
        'toolId': 'pdf_to_powerpoint',
        'label': 'Convert PDF to PowerPoint (PPTX)',
        'requiresFile': true,
        'targetFormat': 'pptx',
      };
    }
    if (text.contains('excel to pdf') || text.contains('convert xlsx to pdf')) {
      return {
        'toolId': 'excel_to_pdf',
        'label': 'Convert Excel to PDF',
        'requiresFile': true,
        'targetFormat': 'pdf',
      };
    }
    return null;
  }

  /// Executes any of the 74 PDF tools using AiToolOrchestrator
  Future<void> executeConversion({
    required String toolId,
    File? file,
    Map<String, dynamic>? params,
  }) async {
    _isSending = true;
    _errorMessage = null;
    notifyListeners();

    File? targetFile = file;
    if (targetFile == null && _attachedDocumentLocalPath != null) {
      targetFile = File(_attachedDocumentLocalPath!);
    }

    if (targetFile == null || !targetFile.existsSync()) {
      _isSending = false;
      _messages.add(
        AiMessageModel(
          id: 'msg_${DateTime.now().millisecondsSinceEpoch}',
          conversationId: _currentConversation?.id ?? '',
          sender: 'ASSISTANT',
          content: 'Please attach a document first using the "+" button below to perform this operation.',
          createdAt: DateTime.now(),
        ),
      );
      notifyListeners();
      return;
    }

    final originalName = targetFile.path.split(Platform.pathSeparator).last;
    final assistantMsgId = 'msg_${DateTime.now().millisecondsSinceEpoch}';

    // Add live execution progress card
    final progressMsg = AiMessageModel(
      id: assistantMsgId,
      conversationId: _currentConversation?.id ?? '',
      sender: 'ASSISTANT',
      content: 'Executing operation on "$originalName"...',
      status: 'PROCESSING',
      executionStage: 'Preparing input file',
      toolCall: {'toolId': toolId, 'label': toolId},
      createdAt: DateTime.now(),
    );
    _messages.add(progressMsg);
    notifyListeners();

    try {
      final execResult = await AiToolOrchestrator.executeTool(
        toolId: toolId,
        inputFile: targetFile,
        params: params ?? const {},
        onStageChange: (stage) {
          final idx = _messages.indexWhere((m) => m.id == assistantMsgId);
          if (idx != -1) {
            _messages[idx] = _messages[idx].copyWith(executionStage: stage);
            notifyListeners();
          }
        },
      );

      final idx = _messages.indexWhere((m) => m.id == assistantMsgId);
      if (idx != -1) {
        if (execResult.success) {
          _messages[idx] = _messages[idx].copyWith(
            content:
                '🎉 ${execResult.completionMessage}\n\nOperation completed successfully on "$originalName".',
            status: 'COMPLETED',
            executionStage: null,
            convertedFilePath: execResult.outputFilePath,
            fileSizeBytes: execResult.outputFileSize,
            fileMimeType: execResult.outputMimeType,
            toolCall: {
              'toolId': execResult.toolId,
              'toolName': execResult.toolName,
              'originalSize':
                  execResult.originalFileSize ?? targetFile.lengthSync(),
              'outputSize': execResult.outputFileSize,
              'reductionPercentage': execResult.reductionPercentage,
              'status': 'COMPLETED',
            },
          );
          // Context chaining:
          if (execResult.outputFilePath != null) {
            _attachedDocumentLocalPath = execResult.outputFilePath;
            _attachedDocumentTitle = execResult.outputFileName;
            _attachedDocumentSizeBytes = execResult.outputFileSize;
            _attachedDocumentMimeType = execResult.outputMimeType;
            _attachedDocumentIsLocal = true;
          }
        } else {
          _messages[idx] = _messages[idx].copyWith(
            content: '❌ Operation failed: ${execResult.errorMessage}',
            status: 'FAILED',
            executionStage: null,
            toolCall: {'toolId': toolId, 'status': 'FAILED'},
          );
        }
      }
    } catch (e) {
      final idx = _messages.indexWhere((m) => m.id == assistantMsgId);
      if (idx != -1) {
        _messages[idx] = _messages[idx].copyWith(
          content:
              '❌ Operation encountered an error: ${e.toString().replaceFirst("Exception: ", "")}',
          status: 'FAILED',
          executionStage: null,
        );
      }
    } finally {
      _isSending = false;
      notifyListeners();
    }
  }

  /// Regenerates the last assistant response
  Future<void> regenerateLastResponse() async {
    if (_isSending || _messages.isEmpty) return;

    // Find the last user message
    int lastUserIdx = -1;
    for (int i = _messages.length - 1; i >= 0; i--) {
      if (_messages[i].isUser) {
        lastUserIdx = i;
        break;
      }
    }

    if (lastUserIdx == -1) return;

    final lastUserText = _messages[lastUserIdx].content;

    // Remove any assistant responses after that user message
    while (_messages.length > lastUserIdx + 1) {
      _messages.removeLast();
    }
    // Remove the user message itself as sendMessage will re-add it
    _messages.removeAt(lastUserIdx);
    notifyListeners();

    await sendMessage(lastUserText);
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
