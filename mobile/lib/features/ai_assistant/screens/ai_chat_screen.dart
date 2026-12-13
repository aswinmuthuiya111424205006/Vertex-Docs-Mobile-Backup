import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/theme/ai_agent_theme.dart';
import '../../../core/utils/date_formatter.dart';
import '../../documents/models/document_model.dart';
import '../../documents/providers/document_provider.dart';
import '../../documents/services/document_api_service.dart';
import '../../pdf_tools/widgets/local_vault_pdf_picker_modal.dart';
import '../models/assistant_usage_model.dart';
import '../providers/ai_assistant_provider.dart';
import '../services/text_to_speech_service.dart';
import '../widgets/attached_document_card.dart';
import '../widgets/chat_bubble.dart';
import '../../auth/providers/auth_provider.dart';
import '../../legal/widgets/cloud_ai_consent_dialog.dart';

class AiChatScreen extends StatefulWidget {
  final String? initialDocumentId;
  final String? initialDocumentTitle;
  final bool initialIsLocal;
  final String? initialLocalPath;
  final String? initialPrompt;

  const AiChatScreen({
    super.key,
    this.initialDocumentId,
    this.initialDocumentTitle,
    this.initialIsLocal = false,
    this.initialLocalPath,
    this.initialPrompt,
  });

  @override
  State<AiChatScreen> createState() => _AiChatScreenState();
}

class _AiChatScreenState extends State<AiChatScreen>
    with SingleTickerProviderStateMixin {
  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  bool _initialized = false;

  // Voice recording state
  bool _isRecording = false;
  int _recordingSeconds = 0;
  Timer? _recordingTimer;
  int _lastRecognizedVoiceDuration = 0;
  late AnimationController _pulseController;
  late Animation<double> _pulseAnimation;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    _pulseAnimation = Tween<double>(begin: 0.85, end: 1.15).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _initialize();
    });
  }

  @override
  void dispose() {
    TextToSpeechService().stop();
    _recordingTimer?.cancel();
    _pulseController.dispose();
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _initialize() {
    if (_initialized) return;
    _initialized = true;

    final provider = context.read<AiAssistantProvider>();
    provider.loadConversations();
    provider.loadUsage();

    if (widget.initialDocumentTitle != null) {
      provider.startNewConversation(
        documentId: widget.initialDocumentId,
        documentTitle: widget.initialDocumentTitle,
        isLocal: widget.initialIsLocal,
        localPath: widget.initialLocalPath,
      );
    }

    if (widget.initialPrompt != null &&
        widget.initialPrompt!.trim().isNotEmpty) {
      _inputController.text = widget.initialPrompt!.trim();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _handleSendMessage();
        }
      });
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _handleSendMessage() async {
    final text = _inputController.text.trim();
    if (text.isEmpty) return;

    final provider = context.read<AiAssistantProvider>();

    // Zero cloud consent required for local Ollama; only require Cloud AI consent for cloud providers
    if (!provider.isLocalAi) {
      final auth = context.read<AuthProvider>();
      if (auth.currentUser?.cloudAiConsent != true) {
        final consented = await CloudAiConsentDialog.show(context);
        if (!mounted) return;
        if (consented) {
          await auth.updateCloudAiConsent(true);
          if (!mounted) return;
        } else {
          return;
        }
      }
    }

    final duration = _lastRecognizedVoiceDuration;
    _lastRecognizedVoiceDuration = 0;
    _inputController.clear();

    provider
        .sendMessage(
          text,
          voiceDurationSeconds: duration > 0 ? duration : null,
          inputType: duration > 0 ? 'voice' : 'text',
        )
        .then((_) {
          _scrollToBottom();
        });
  }

  // ==================== VOICE RECOGNITION ====================

  Future<void> _startRecording() async {
    final provider = context.read<AiAssistantProvider>();

    if (provider.isVoiceLimitReached) {
      _showVoiceLimitDialog();
      return;
    }

    setState(() {
      _recordingSeconds = 0;
      _isRecording = true;
    });
    _pulseController.repeat(reverse: true);

    _recordingTimer?.cancel();
    _recordingTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (mounted) {
        setState(() {
          _recordingSeconds++;
        });
      }
    });

    final success = await provider.startVoiceRecording(
      onResult: (words, isFinal) {
        if (mounted) {
          setState(() {
            _inputController.text = words;
            _inputController.selection = TextSelection.fromPosition(
              TextPosition(offset: _inputController.text.length),
            );
          });
        }
      },
      onError: (errMsg) {
        _stopRecordingTimer();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(errMsg),
              backgroundColor: AppColors.error,
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      },
    );

    if (!success) {
      _stopRecordingTimer();
    }
  }

  Future<void> _stopRecording() async {
    _stopRecordingTimer();
    final provider = context.read<AiAssistantProvider>();
    final duration = await provider.stopVoiceRecording();
    setState(() {
      _lastRecognizedVoiceDuration = duration;
      _isRecording = false;
    });
  }

  Future<void> _cancelRecording() async {
    _stopRecordingTimer();
    final provider = context.read<AiAssistantProvider>();
    await provider.cancelVoiceRecording();
    setState(() {
      _isRecording = false;
      _recordingSeconds = 0;
      _lastRecognizedVoiceDuration = 0;
      _inputController.clear();
    });
  }

  void _stopRecordingTimer() {
    _pulseController.stop();
    _recordingTimer?.cancel();
    _recordingTimer = null;
    if (mounted) {
      setState(() {
        _isRecording = false;
      });
    }
  }

  void _showVoiceLimitDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.mic_off_rounded, color: Color(0xFFF59E0B)),
            SizedBox(width: 8),
            Text('Daily Voice Limit Reached', style: TextStyle(fontSize: 16)),
          ],
        ),
        content: const Text(
          'You have reached your daily limit of 5 minutes for voice input on the Free plan. Upgrade to Vertex Pro to unlock 60 minutes of voice recognition per day.',
          style: TextStyle(fontSize: 13, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text(
              'Cancel',
              style: TextStyle(color: AppColors.textMuted),
            ),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              _navigateToUpgrade();
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            child: const Text(
              'Upgrade to Pro (₹49/mo)',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _navigateToUpgrade() {
    Navigator.of(context).pushNamed('/subscription/upgrade').then((_) {
      if (mounted) {
        context.read<AiAssistantProvider>().loadUsage();
      }
    });
  }

  void _showUsageBottomSheet(BuildContext context, AssistantUsageModel? usage) {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.surfaceColor(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        final provider = context.read<AiAssistantProvider>();
        final isPro = usage?.isPro ?? false;
        final msgsLimit = provider.dailyMessageLimit;
        final msgsRemaining = provider.remainingQuota;
        final msgsUsed = (msgsLimit - msgsRemaining).clamp(0, msgsLimit);
        final voiceUsed = usage?.voiceMinutesUsed ?? 0.0;
        final voiceLimit = usage?.dailyVoiceMinutes ?? 5.0;
        final voiceRemaining = usage?.voiceMinutesRemaining ?? 5.0;

        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'AI Assistant Entitlements',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: AppColors.primary,
                        ),
                      ),
                      Text(
                        'Active: ${provider.activeModelName} (${provider.isLocalAi ? "Local AI" : "Cloud"})',
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: isPro
                          ? const Color(0xFFFEF3C7)
                          : AppColors.royalBlueSoft,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: isPro
                            ? const Color(0xFFF59E0B)
                            : AppColors.border,
                      ),
                    ),
                    child: Text(
                      isPro ? 'PRO TIER' : 'FREE TIER',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: isPro
                            ? const Color(0xFFB45309)
                            : AppColors.primary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),

              // Messages Quota Progress
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    provider.isLocalAi
                        ? 'Ollama Requests (Daily)'
                        : 'Cloud AI Messages (Daily)',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  Text(
                    '$msgsUsed / $msgsLimit ($msgsRemaining left)',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              LinearProgressIndicator(
                value: msgsLimit > 0
                    ? (msgsUsed / msgsLimit).clamp(0.0, 1.0)
                    : 0,
                backgroundColor: AppColors.surfaceMuted,
                color: msgsRemaining <= 2 ? AppColors.error : AppColors.primary,
                minHeight: 6,
                borderRadius: BorderRadius.circular(3),
              ),
              const SizedBox(height: 16),

              // Voice Quota Progress
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Voice Recognition (Daily)',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  Text(
                    '${voiceUsed.toStringAsFixed(1)} / ${voiceLimit.toInt()} min (${voiceRemaining.toStringAsFixed(1)} min left)',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              LinearProgressIndicator(
                value: voiceLimit > 0
                    ? (voiceUsed / voiceLimit).clamp(0.0, 1.0)
                    : 0,
                backgroundColor: AppColors.surfaceMuted,
                color: voiceRemaining <= 1.0
                    ? AppColors.error
                    : const Color(0xFF10B981),
                minHeight: 6,
                borderRadius: BorderRadius.circular(3),
              ),
              const SizedBox(height: 16),

              // Reset Notice
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.surfaceMuted,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.borderSubtle),
                ),
                child: const Row(
                  children: [
                    Icon(
                      Icons.schedule_rounded,
                      size: 16,
                      color: AppColors.textSecondary,
                    ),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Daily limits reset automatically at midnight UTC (5:30 AM IST).',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              if (!isPro)
                SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: ElevatedButton.icon(
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      _navigateToUpgrade();
                    },
                    icon: const Icon(
                      Icons.workspace_premium_rounded,
                      color: Colors.white,
                      size: 18,
                    ),
                    label: const Text(
                      'Upgrade to Vertex Pro (₹49/month)',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  void _showModelSelector(BuildContext context) {
    final provider = context.read<AiAssistantProvider>();
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.surfaceColor(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: AppColors.border,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Select AI Engine',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: AppColors.primary,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: provider.isOllamaOnline
                                ? const Color(0xFFDCFCE7)
                                : const Color(0xFFFEF3C7),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: provider.isOllamaOnline
                                  ? const Color(0xFF86EFAC)
                                  : const Color(0xFFFCD34D),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  color: provider.isOllamaOnline
                                      ? const Color(0xFF16A34A)
                                      : const Color(0xFFD97706),
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 5),
                              Text(
                                provider.isOllamaOnline
                                    ? 'Ollama Online'
                                    : 'Ollama Offline',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: provider.isOllamaOnline
                                      ? const Color(0xFF15803D)
                                      : const Color(0xFFB45309),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    // Option 1: Qwen3 1.7B (Local AI)
                    _buildModelOptionTile(
                      ctx,
                      provider: provider,
                      type: AiProviderType.ollama,
                      title: 'Qwen3 1.7B (Local AI)',
                      subtitle: 'Fast, secure on-device processing via Ollama (Zero cloud egress)',
                      icon: Icons.offline_bolt_rounded,
                      iconColor: const Color(0xFF16A34A),
                      isOnline: provider.isOllamaOnline,
                    ),

                    const Divider(height: 16),

                    // Option 2: Gemini 1.5 Flash
                    _buildModelOptionTile(
                      ctx,
                      provider: provider,
                      type: AiProviderType.gemini,
                      title: 'Gemini 1.5 Flash (Cloud)',
                      subtitle: 'Multimodal document comprehension and feature recommendations',
                      icon: Icons.auto_awesome,
                      iconColor: AppColors.primary,
                    ),

                    const Divider(height: 16),

                    // Option 3: OpenAI GPT-4o Mini
                    _buildModelOptionTile(
                      ctx,
                      provider: provider,
                      type: AiProviderType.openai,
                      title: 'GPT-4o Mini (Cloud)',
                      subtitle: 'Lightweight OpenAI intelligence for structured reasoning',
                      icon: Icons.psychology_rounded,
                      iconColor: const Color(0xFF0D9488),
                    ),

                    const SizedBox(height: 16),

                    // Streaming Toggle
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceMuted,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppColors.borderSubtle),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Row(
                            children: [
                              Icon(
                                Icons.stream_rounded,
                                size: 18,
                                color: AppColors.primary,
                              ),
                              SizedBox(width: 8),
                              Text(
                                'Token Streaming (SSE)',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          Switch.adaptive(
                            value: provider.useStreaming,
                            activeTrackColor: AppColors.primary,
                            onChanged: (val) {
                              provider.setUseStreaming(val);
                              setModalState(() {});
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildModelOptionTile(
    BuildContext ctx, {
    required AiAssistantProvider provider,
    required AiProviderType type,
    required String title,
    required String subtitle,
    required IconData icon,
    required Color iconColor,
    bool? isOnline,
  }) {
    final isSelected = provider.selectedProvider == type;
    return InkWell(
      onTap: () {
        provider.setSelectedProvider(type);
        Navigator.of(ctx).pop();
      },
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.royalBlueSoft : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          border: isSelected ? Border.all(color: AppColors.border) : null,
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: iconColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(icon, size: 20, color: iconColor),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: isSelected
                              ? FontWeight.w800
                              : FontWeight.w600,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      if (isOnline != null) ...[
                        const SizedBox(width: 6),
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: isOnline
                                ? const Color(0xFF16A34A)
                                : const Color(0xFFD97706),
                            shape: BoxShape.circle,
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            if (isSelected)
              const Icon(
                Icons.check_circle_rounded,
                color: AppColors.primary,
                size: 20,
              ),
          ],
        ),
      ),
    );
  }

  void _showLanguageSelector(BuildContext context) {
    final provider = context.read<AiAssistantProvider>();
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.surfaceColor(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Select Speech Language',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(height: 12),
            _buildLocaleOption('en_US', 'English (United States)', provider),
            _buildLocaleOption('en_IN', 'English (India)', provider),
            _buildLocaleOption('ta_IN', 'Tamil - தமிழ் (India)', provider),
          ],
        ),
      ),
    );
  }

  Widget _buildLocaleOption(
    String localeId,
    String label,
    AiAssistantProvider provider,
  ) {
    final isSelected = provider.selectedLocale == localeId;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(
        label,
        style: TextStyle(
          fontSize: 14,
          fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
          color: isSelected ? AppColors.primary : AppColors.textPrimary,
        ),
      ),
      trailing: isSelected
          ? const Icon(Icons.check_circle_rounded, color: AppColors.primary)
          : null,
      onTap: () {
        provider.setLocale(localeId);
        Navigator.of(context).pop();
      },
    );
  }

  Future<void> _confirmAndIndexLocalDocument(
    BuildContext context,
    DocumentModel localDoc,
  ) async {
    final auth = context.read<AuthProvider>();
    if (auth.currentUser?.cloudAiConsent != true) {
      final consented = await CloudAiConsentDialog.show(
        context,
        documentTitle: localDoc.title,
      );
      if (consented) {
        await auth.updateCloudAiConsent(true);
      } else {
        return;
      }
    }
    if (!context.mounted) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppColors.royalBlueSoft,
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(
                Icons.security_rounded,
                color: AppColors.accentViolet,
                size: 20,
              ),
            ),
            const SizedBox(width: 10),
            const Expanded(
              child: Text(
                'AI Privacy & Indexing',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: AppColors.primary,
                ),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'To enable page-level Q&A and citations for "${localDoc.title}", Vertex AI will securely process this document on the encrypted processing engine.',
              style: const TextStyle(
                fontSize: 13,
                height: 1.4,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.surfaceMuted,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppColors.borderSubtle),
              ),
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '• Transmitted securely via HTTPS/TLS to Cloud AI providers (Google Gemini / OpenAI API)',
                    style: TextStyle(
                      fontSize: 11,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  SizedBox(height: 4),
                  Text(
                    '• Processed according to applicable provider commercial API data usage policies',
                    style: TextStyle(
                      fontSize: 11,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  SizedBox(height: 4),
                  Text(
                    '• Self-hosted models (Ollama) run on JM Doxs secure servers without third-party transmission',
                    style: TextStyle(
                      fontSize: 11,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text(
              'Cancel',
              style: TextStyle(color: AppColors.textMuted),
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            child: const Text(
              'Proceed & Index',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );

    if (confirmed != true || !context.mounted) return;

    final aiProvider = context.read<AiAssistantProvider>();

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Row(
          children: [
            SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Colors.white,
              ),
            ),
            SizedBox(width: 12),
            Expanded(
              child: Text(
                'Uploading document securely to AI Indexing Engine...',
                style: TextStyle(fontSize: 13),
              ),
            ),
          ],
        ),
        duration: Duration(seconds: 4),
        behavior: SnackBarBehavior.floating,
      ),
    );

    final docPath = localDoc.storagePath;
    if (docPath == null || docPath.isEmpty) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Document file is not stored locally.'),
            backgroundColor: AppColors.error,
          ),
        );
      }
      return;
    }

    try {
      final uploadDoc = await DocumentApiService.uploadDocument(
        file: File(docPath),
        title: localDoc.title,
      );

      final cloudDocId = uploadDoc.id;

      final success = await aiProvider.ingestDocument(cloudDocId);
      if (success && context.mounted) {
        aiProvider.attachDocument(
          title: localDoc.title,
          id: cloudDocId,
          isLocal: false,
          localPath: docPath,
        );

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Document successfully indexed! You can now ask questions.',
              style: TextStyle(fontSize: 13),
            ),
            backgroundColor: Color(0xFF10B981),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to index document: $e'),
            backgroundColor: AppColors.error,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  void _showAttachmentPicker(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.surfaceColor(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: AppColors.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const Text(
                'Attach Document for AI Processing',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(height: 16),
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.royalBlueSoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.cloud_outlined,
                    color: AppColors.accentViolet,
                  ),
                ),
                title: const Text(
                  'From Cloud Vault',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: const Text(
                  'Select existing indexed document in Cloud Vault',
                  style: TextStyle(fontSize: 12),
                ),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _pickFromCloudVault(context);
                },
              ),
              const Divider(height: 1),
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF3E8FF),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.shield_outlined,
                    color: Color(0xFF9333EA),
                  ),
                ),
                title: const Text(
                  'From Local Vault',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: const Text(
                  'Select device-only encrypted document (Index on demand)',
                  style: TextStyle(fontSize: 12),
                ),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _pickFromLocalVault(context);
                },
              ),
              const Divider(height: 1),
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFECFDF5),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.upload_file_rounded,
                    color: Color(0xFF10B981),
                  ),
                ),
                title: const Text(
                  'Pick from Device Storage',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: const Text(
                  'Browse device files and attach',
                  style: TextStyle(fontSize: 12),
                ),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _pickFromDeviceStorage(context);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _pickFromCloudVault(BuildContext context) async {
    final docProvider = context.read<DocumentProvider>();
    await docProvider.loadDocuments();

    if (!context.mounted) return;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surfaceColor(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.6,
          maxChildSize: 0.9,
          builder: (_, scrollController) {
            final docs = docProvider.documents;
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.cloud_done_rounded,
                        color: AppColors.accentViolet,
                      ),
                      const SizedBox(width: 8),
                      const Text(
                        'Select Cloud Document',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => Navigator.of(ctx).pop(),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: docs.isEmpty
                      ? const Center(child: Text('No cloud documents found.'))
                      : ListView.builder(
                          controller: scrollController,
                          itemCount: docs.length,
                          itemBuilder: (c, i) {
                            final doc = docs[i];
                            return ListTile(
                              leading: const Icon(
                                Icons.picture_as_pdf_rounded,
                                color: AppColors.primary,
                              ),
                              title: Text(
                                doc.title,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              subtitle: Text(
                                '${doc.formattedSize} • Uploaded ${doc.formattedDate}',
                                style: const TextStyle(fontSize: 11),
                              ),
                              onTap: () {
                                Navigator.of(ctx).pop();
                                context
                                    .read<AiAssistantProvider>()
                                    .attachDocument(
                                      title: doc.title,
                                      id: doc.id,
                                      isLocal: false,
                                      sizeBytes: doc.fileSizeBytes,
                                      mimeType: doc.mimeType,
                                    );
                              },
                            );
                          },
                        ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _pickFromLocalVault(BuildContext context) async {
    final selectedDocs = await LocalVaultPdfPickerModal.show(context);
    if (selectedDocs != null && selectedDocs.isNotEmpty && context.mounted) {
      final doc = selectedDocs.first;
      final provider = context.read<AiAssistantProvider>();
      if (provider.isLocalAi) {
        // Local Ollama: attach directly from local storage with ZERO cloud transmission
        provider.attachDocument(
          title: doc.fileName.isNotEmpty ? doc.fileName : doc.title,
          id: doc.id.isNotEmpty ? doc.id : null,
          isLocal: true,
          localPath: doc.storagePath,
          sizeBytes: doc.fileSizeBytes,
          mimeType: doc.mimeType,
        );
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Attached "${doc.title}" for Local Ollama processing (100% on-device).',
              style: const TextStyle(fontSize: 13),
            ),
            backgroundColor: const Color(0xFF10B981),
            behavior: SnackBarBehavior.floating,
          ),
        );
      } else {
        // Cloud AI: index document securely
        _confirmAndIndexLocalDocument(context, doc);
      }
    }
  }

  Future<void> _pickFromDeviceStorage(BuildContext context) async {
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf', 'doc', 'docx', 'txt'],
      );

      if (files.isNotEmpty && files.first.path != null) {
        final filePath = files.first.path!;
        final fileName = files.first.name;
        final file = File(filePath);
        final sizeBytes = await file.length();

        if (!context.mounted) return;

        context.read<AiAssistantProvider>().attachDocument(
          title: fileName,
          isLocal: true,
          localPath: filePath,
          sizeBytes: sizeBytes,
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not access device file: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    }
  }

  void _showConversationHistory(BuildContext context) {
    final provider = context.read<AiAssistantProvider>();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surfaceColor(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.65,
          maxChildSize: 0.9,
          builder: (_, scrollController) {
            final convs = provider.conversations;
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.history_rounded,
                        color: AppColors.primary,
                      ),
                      const SizedBox(width: 8),
                      const Text(
                        'Past Conversations',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: AppColors.primary,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => Navigator.of(ctx).pop(),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: convs.isEmpty
                      ? const Center(
                          child: Text(
                            'No conversation history yet.',
                            style: TextStyle(color: AppColors.textMuted),
                          ),
                        )
                      : ListView.builder(
                          controller: scrollController,
                          itemCount: convs.length,
                          itemBuilder: (c, idx) {
                            final conv = convs[idx];
                            final isCurrent =
                                provider.currentConversation?.id == conv.id;
                            return ListTile(
                              selected: isCurrent,
                              selectedTileColor: AppColors.royalBlueSoft,
                              leading: Icon(
                                isCurrent
                                    ? Icons.chat_bubble_rounded
                                    : Icons.chat_bubble_outline_rounded,
                                color: isCurrent
                                    ? AppColors.primary
                                    : AppColors.textSecondary,
                              ),
                              title: Text(
                                conv.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontWeight: isCurrent
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                ),
                              ),
                              subtitle: Text(
                                DateFormatter.formatShortDate(conv.updatedAt),
                                style: const TextStyle(fontSize: 11),
                              ),
                              trailing: IconButton(
                                icon: const Icon(
                                  Icons.delete_outline_rounded,
                                  size: 18,
                                  color: AppColors.textMuted,
                                ),
                                onPressed: () {
                                  provider.deleteConversation(conv.id);
                                },
                              ),
                              onTap: () {
                                Navigator.of(ctx).pop();
                                provider.selectConversation(conv.id);
                              },
                            );
                          },
                        ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  // ==================== BUILD UI ====================

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AiAssistantProvider>();
    final usage = provider.usage;
    final isPro = usage?.isPro ?? false;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: isDark
          ? AiAgentTheme.black
          : AiAgentTheme.lightBackground,
      appBar: AppBar(
        backgroundColor: isDark ? AiAgentTheme.darkSurface : Colors.white,
        elevation: 0.5,
        centerTitle: false,
        titleSpacing: 0,
        leading: IconButton(
          icon: Icon(
            Icons.arrow_back_rounded,
            color: isDark ? Colors.white : const Color(0xFF14231A),
          ),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: InkWell(
          onTap: () => _showModelSelector(context),
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // JM Vertex Docs Emblem
                Container(
                  padding: const EdgeInsets.all(5),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [AiAgentTheme.primaryGreen, Color(0xFF00963E)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(7),
                    boxShadow: [
                      BoxShadow(
                        color: AiAgentTheme.primaryGreen.withValues(
                          alpha: 0.35,
                        ),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.auto_awesome_rounded,
                    size: 15,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(
                              'Vertex Docs AI',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                                color: isDark
                                    ? Colors.white
                                    : const Color(0xFF14231A),
                                letterSpacing: -0.2,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 3),
                          Icon(
                            Icons.arrow_drop_down_rounded,
                            size: 16,
                            color: isDark
                                ? AiAgentTheme.neonGreen
                                : const Color(0xFF5B6B60),
                          ),
                        ],
                      ),
                      const SizedBox(height: 1),
                      _buildConnectionStatus(provider),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          // Entitlement Badge
          InkWell(
            onTap: () => _showUsageBottomSheet(context, usage),
            borderRadius: BorderRadius.circular(10),
            child: Container(
              margin: const EdgeInsets.symmetric(vertical: 14, horizontal: 2),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: isPro
                    ? const Color(0xFFFEF3C7)
                    : (isDark
                          ? const Color(0xFF14231A)
                          : const Color(0xFFE9F8EE)),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: isPro
                      ? const Color(0xFFF59E0B)
                      : AiAgentTheme.primaryGreen.withValues(alpha: 0.3),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    isPro ? Icons.star_rounded : Icons.bolt_rounded,
                    size: 11,
                    color: isPro
                        ? const Color(0xFFB45309)
                        : AiAgentTheme.primaryGreen,
                  ),
                  const SizedBox(width: 2),
                  Text(
                    '${provider.remainingQuota} / ${provider.dailyMessageLimit} left',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: isPro
                          ? const Color(0xFFB45309)
                          : (isDark
                                ? AiAgentTheme.neonGreen
                                : AiAgentTheme.primaryGreen),
                    ),
                  ),
                ],
              ),
            ),
          ),
          IconButton(
            icon: Icon(
              Icons.history_rounded,
              color: isDark ? Colors.white : AiAgentTheme.primaryGreen,
              size: 20,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 6),
            constraints: const BoxConstraints(),
            tooltip: 'Conversation History',
            onPressed: () => _showConversationHistory(context),
          ),
          PopupMenuButton<String>(
            icon: Icon(
              Icons.more_vert_rounded,
              color: isDark ? Colors.white : const Color(0xFF14231A),
              size: 20,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 6),
            constraints: const BoxConstraints(),
            tooltip: 'More options',
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            color: isDark ? AiAgentTheme.darkSurface : Colors.white,
            onSelected: (value) {
              switch (value) {
                case 'new_chat':
                  provider.startNewConversation();
                  break;
                case 'model_select':
                  _showModelSelector(context);
                  break;
                case 'speech_lang':
                  _showLanguageSelector(context);
                  break;
                case 'clear_chat':
                  if (provider.currentConversation != null) {
                    provider.deleteConversation(
                      provider.currentConversation!.id,
                    );
                  } else {
                    provider.startNewConversation();
                  }
                  break;
              }
            },
            itemBuilder: (ctx) => [
              PopupMenuItem(
                value: 'new_chat',
                child: Row(
                  children: [
                    Icon(
                      Icons.add_comment_outlined,
                      size: 18,
                      color: isDark ? Colors.white : AiAgentTheme.black,
                    ),
                    const SizedBox(width: 10),
                    Text(
                      'New Conversation',
                      style: TextStyle(
                        fontSize: 13,
                        color: isDark ? Colors.white : AiAgentTheme.black,
                      ),
                    ),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'model_select',
                child: Row(
                  children: [
                    Icon(
                      Icons.tune_rounded,
                      size: 18,
                      color: isDark ? Colors.white : AiAgentTheme.black,
                    ),
                    const SizedBox(width: 10),
                    Text(
                      'Select AI Model',
                      style: TextStyle(
                        fontSize: 13,
                        color: isDark ? Colors.white : AiAgentTheme.black,
                      ),
                    ),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'speech_lang',
                child: Row(
                  children: [
                    Icon(
                      Icons.language_rounded,
                      size: 18,
                      color: isDark ? Colors.white : AiAgentTheme.black,
                    ),
                    const SizedBox(width: 10),
                    Text(
                      'Speech Language',
                      style: TextStyle(
                        fontSize: 13,
                        color: isDark ? Colors.white : AiAgentTheme.black,
                      ),
                    ),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'clear_chat',
                child: const Row(
                  children: [
                    Icon(
                      Icons.delete_outline_rounded,
                      size: 18,
                      color: Colors.redAccent,
                    ),
                    SizedBox(width: 10),
                    Text(
                      'Clear Chat',
                      style: TextStyle(fontSize: 13, color: Colors.redAccent),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            // Attached Document Bar
            if (provider.hasAttachedDocument)
              AttachedDocumentCard(
                title: provider.attachedDocumentTitle!,
                isLocal: provider.attachedDocumentIsLocal,
                onDetach: () => provider.detachDocument(),
              ),

            // Quota Limit Warning Banner
            if (provider.isLimitReached)
              _buildQuotaExceededBanner(context, provider),

            // Error Banner
            if (provider.errorMessage != null)
              _buildErrorBanner(context, provider.errorMessage!),

            // Notice
            if (provider.pendingNotice != null)
              _buildPendingNoticeBanner(context, provider.pendingNotice!),

            // Chat Messages / Empty State
            Expanded(
              child: provider.isLoading
                  ? const Center(
                      child: CircularProgressIndicator(
                        color: AiAgentTheme.primaryGreen,
                      ),
                    )
                  : provider.messages.isEmpty
                  ? _buildEmptyState(context)
                  : _buildMessageList(context, provider),
            ),

            // Sending Indicator
            if (provider.isSending) _buildTypingIndicator(),

            // Bottom Input Row
            _buildInputRow(context, provider),
          ],
        ),
      ),
    );
  }

  Widget _buildQuotaExceededBanner(
    BuildContext context,
    AiAssistantProvider provider,
  ) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFFDE68A)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.warning_amber_rounded,
            size: 20,
            color: Color(0xFFD97706),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Daily AI Quota Reached',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF92400E),
                  ),
                ),
                Text(
                  'You used all ${provider.usage?.dailyMessageLimit ?? 20} messages today. Upgrade to Vertex Pro for 200/day.',
                  style: const TextStyle(
                    fontSize: 11,
                    color: Color(0xFF78350F),
                  ),
                ),
              ],
            ),
          ),
          ElevatedButton(
            onPressed: _navigateToUpgrade,
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF6C35E8),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            child: const Text(
              'Upgrade',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorBanner(BuildContext context, String message) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.errorSoft,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.error.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.error_outline_rounded,
            size: 18,
            color: AppColors.error,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.error,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          IconButton(
            icon: const Icon(
              Icons.close_rounded,
              size: 16,
              color: AppColors.error,
            ),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
            onPressed: () => context.read<AiAssistantProvider>().clearError(),
          ),
        ],
      ),
    );
  }

  Widget _buildPendingNoticeBanner(BuildContext context, String notice) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFEFF6FF),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: AppColors.accentViolet.withValues(alpha: 0.3),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.info_outline_rounded,
            size: 18,
            color: AppColors.accentViolet,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Recommendation Engine Notice',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: AppColors.primary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  notice,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppColors.textPrimary,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(
              Icons.close_rounded,
              size: 16,
              color: AppColors.accentViolet,
            ),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
            onPressed: () =>
                context.read<AiAssistantProvider>().clearPendingNotice(),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const SizedBox(height: 16),
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [AiAgentTheme.primaryGreen, Color(0xFF00963E)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: AiAgentTheme.primaryGreen.withValues(alpha: 0.35),
                  blurRadius: 16,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: const Icon(
              Icons.auto_awesome_rounded,
              size: 32,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            'Vertex Docs AI',
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w800,
              color: isDark ? Colors.white : const Color(0xFF14231A),
              letterSpacing: -0.4,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Intelligent document assistant',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: isDark
                  ? AiAgentTheme.neonGreen
                  : AiAgentTheme.primaryGreen,
            ),
          ),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              'Speak or type naturally. Ask anything about your PDFs, execute conversions, or run multi-step automations.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5,
                color: isDark
                    ? const Color(0xFF9EABA2)
                    : AppColors.textSecondary,
                height: 1.4,
              ),
            ),
          ),
          const SizedBox(height: 20),

          // Starter Prompts
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'Sample Inquiries',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: isDark ? Colors.white : const Color(0xFF14231A),
              ),
            ),
          ),
          const SizedBox(height: 10),
          _buildPromptChip(
            'Summarize the primary takeaways from this document',
            isDark: isDark,
          ),
          _buildPromptChip(
            'What are the key financial numbers and tables?',
            isDark: isDark,
          ),
          _buildPromptChip(
            'Translate this document into Tamil (தமிழ் மொழியாக்கம்)',
            isDark: isDark,
          ),
          _buildPromptChip(
            'Identify all deadlines, dates, and action items',
            isDark: isDark,
          ),
        ],
      ),
    );
  }

  Widget _buildPromptChip(String text, {bool isDark = false}) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          backgroundColor: isDark ? AiAgentTheme.darkSurface : Colors.white,
          side: BorderSide(
            color: isDark
                ? AiAgentTheme.deepGreen
                : AiAgentTheme.primaryGreen.withValues(alpha: 0.25),
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        onPressed: () {
          _inputController.text = text;
          _handleSendMessage();
        },
        child: Row(
          children: [
            Icon(
              Icons.chat_bubble_outline_rounded,
              size: 16,
              color: isDark
                  ? AiAgentTheme.neonGreen
                  : AiAgentTheme.primaryGreen,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                text,
                style: TextStyle(
                  fontSize: 12.5,
                  color: isDark ? Colors.white : AppColors.textPrimary,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildConnectionStatus(AiAssistantProvider provider) {
    Color dotColor;
    String statusText;

    if (provider.isLoading) {
      dotColor = const Color(0xFFF59E0B); // Amber
      statusText = 'Connecting...';
    } else if (provider.isLocalAi) {
      if (provider.isOllamaOnline) {
        dotColor = AiAgentTheme.primaryGreen; // Confirmed by backend
        statusText = 'Qwen3 • Local';
      } else if (provider.errorMessage != null) {
        dotColor = const Color(0xFFEF4444); // Error
        statusText = 'Error';
      } else {
        dotColor = const Color(0xFF9CA3AF); // Offline
        statusText = 'Qwen3 • Offline';
      }
    } else {
      dotColor = AiAgentTheme.primaryGreen;
      statusText = '${provider.activeModelName} • Cloud';
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 6,
          height: 6,
          margin: const EdgeInsets.only(right: 5),
          decoration: BoxDecoration(
            color: dotColor,
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: dotColor.withValues(alpha: 0.6),
                blurRadius: 4,
                spreadRadius: 1,
              ),
            ],
          ),
        ),
        Text(
          statusText,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
            color: dotColor == AiAgentTheme.primaryGreen
                ? AiAgentTheme.primaryGreen
                : const Color(0xFFD97706),
          ),
        ),
      ],
    );
  }

  Widget _buildMessageList(BuildContext context, AiAssistantProvider provider) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return ListView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.symmetric(vertical: 12),
      itemCount: provider.messages.length + 1,
      itemBuilder: (ctx, idx) {
        if (idx == 0) {
          return Center(
            child: Container(
              margin: const EdgeInsets.only(top: 4, bottom: 12),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              decoration: BoxDecoration(
                color: isDark
                    ? const Color(0xFF101A14)
                    : const Color(0xFFE9F8EE),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: AiAgentTheme.primaryGreen.withValues(alpha: 0.25),
                ),
              ),
              child: Text(
                'Today',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: isDark
                      ? AiAgentTheme.neonGreen
                      : AiAgentTheme.primaryGreen,
                ),
              ),
            ),
          );
        }
        final message = provider.messages[idx - 1];
        return ChatBubble(
          message: message,
          onSuggestionTap: (query) {
            _inputController.text = query;
            _handleSendMessage();
          },
          onRegenerate: (_) {
            provider.regenerateLastResponse();
          },
        );
      },
    );
  }

  Widget _buildTypingIndicator() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: const Color(0xFFE9F8EE),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: AiAgentTheme.primaryGreen,
              ),
            ),
          ),
          const SizedBox(width: 10),
          const Text(
            'Vertex Docs AI is analyzing your request...',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  // ==================== INPUT ROW WITH VOICE ====================

  Widget _buildInputRow(BuildContext context, AiAssistantProvider provider) {
    final isLimitBlocked = provider.isLimitReached;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 12, 10),
      decoration: BoxDecoration(
        color: isDark ? AiAgentTheme.darkSurface : Colors.white,
        border: Border(
          top: BorderSide(
            color: isDark ? AiAgentTheme.deepGreen : const Color(0xFFE2ECE5),
            width: 1,
          ),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // If recording, show live pulsing recording banner
          if (_isRecording)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF2F2),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: const Color(0xFFFCA5A5)),
              ),
              child: Row(
                children: [
                  ScaleTransition(
                    scale: _pulseAnimation,
                    child: Container(
                      width: 12,
                      height: 12,
                      decoration: const BoxDecoration(
                        color: Color(0xFFEF4444),
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Listening... ${(_recordingSeconds ~/ 60).toString().padLeft(2, '0')}:${(_recordingSeconds % 60).toString().padLeft(2, '0')}',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFFB91C1C),
                    ),
                  ),
                  const Spacer(),
                  // Language badge
                  InkWell(
                    onTap: () => _showLanguageSelector(context),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFFCA5A5)),
                      ),
                      child: Text(
                        provider.selectedLocale == 'ta_IN' ? 'TA' : 'EN',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFFB91C1C),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  // Cancel button
                  IconButton(
                    icon: const Icon(
                      Icons.close_rounded,
                      color: Color(0xFFDC2626),
                      size: 18,
                    ),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    tooltip: 'Cancel Recording',
                    onPressed: _cancelRecording,
                  ),
                  const SizedBox(width: 12),
                  // Done button
                  IconButton(
                    icon: const Icon(
                      Icons.check_circle_rounded,
                      color: Color(0xFF10B981),
                      size: 22,
                    ),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    tooltip: 'Done (Review transcript)',
                    onPressed: _stopRecording,
                  ),
                ],
              ),
            ),

          Row(
            children: [
              IconButton(
                icon: const Icon(
                  Icons.attach_file_rounded,
                  color: AiAgentTheme.primaryGreen,
                ),
                tooltip: 'Attach Document',
                onPressed: () => _showAttachmentPicker(context),
              ),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(
                    color: isLimitBlocked
                        ? (isDark
                              ? const Color(0xFF1E2822)
                              : const Color(0xFFF3F4F6))
                        : (isDark
                              ? const Color(0xFF09120D)
                              : const Color(0xFFF7FAF8)),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color: isLimitBlocked
                          ? (isDark
                                ? const Color(0xFF28362D)
                                : const Color(0xFFE5E7EB))
                          : (isDark
                                ? AiAgentTheme.deepGreen
                                : const Color(0xFFDFE9E1)),
                    ),
                  ),
                  child: TextField(
                    controller: _inputController,
                    enabled: !isLimitBlocked,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _handleSendMessage(),
                    maxLines: 4,
                    minLines: 1,
                    style: TextStyle(
                      fontSize: 14,
                      color: isDark ? Colors.white : AiAgentTheme.black,
                    ),
                    decoration: InputDecoration(
                      hintText: isLimitBlocked
                          ? 'Daily limit reached. Upgrade to Pro.'
                          : (_isRecording
                                ? 'Listening... speak now'
                                : 'Ask anything or give a task...'),
                      hintStyle: TextStyle(
                        fontSize: 13,
                        color: isDark
                            ? const Color(0xFF718078)
                            : AppColors.textMuted,
                      ),
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(vertical: 10),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),

              // Microphone Button
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: _isRecording
                      ? const Color(0xFFFEE2E2)
                      : (isLimitBlocked
                            ? (isDark
                                  ? const Color(0xFF1E2822)
                                  : const Color(0xFFF3F4F6))
                            : (isDark
                                  ? const Color(0xFF09120D)
                                  : const Color(0xFFE9F8EE))),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: _isRecording
                        ? const Color(0xFFEF4444)
                        : (isDark
                              ? AiAgentTheme.deepGreen
                              : const Color(0xFFDFE9E1)),
                  ),
                ),
                child: IconButton(
                  icon: Icon(
                    _isRecording ? Icons.stop_rounded : Icons.mic_rounded,
                    color: _isRecording
                        ? const Color(0xFFEF4444)
                        : (isLimitBlocked
                              ? AppColors.textMuted
                              : AiAgentTheme.primaryGreen),
                    size: 20,
                  ),
                  tooltip: _isRecording ? 'Stop Recording' : 'Voice Input',
                  onPressed: isLimitBlocked
                      ? null
                      : (_isRecording ? _stopRecording : _startRecording),
                ),
              ),

              const SizedBox(width: 6),

              // Send Message Button
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  gradient: isLimitBlocked
                      ? null
                      : const LinearGradient(
                          colors: [
                            AiAgentTheme.primaryGreen,
                            Color(0xFF00963E),
                          ],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                  color: isLimitBlocked ? const Color(0xFFE5E7EB) : null,
                  shape: BoxShape.circle,
                  boxShadow: isLimitBlocked
                      ? null
                      : [
                          BoxShadow(
                            color: AiAgentTheme.primaryGreen.withValues(
                              alpha: 0.35,
                            ),
                            blurRadius: 6,
                            offset: const Offset(0, 2),
                          ),
                        ],
                ),
                child: IconButton(
                  icon: const Icon(
                    Icons.arrow_upward_rounded,
                    color: Colors.white,
                    size: 20,
                  ),
                  tooltip: 'Send Message',
                  onPressed: (provider.isSending || isLimitBlocked)
                      ? null
                      : _handleSendMessage,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
