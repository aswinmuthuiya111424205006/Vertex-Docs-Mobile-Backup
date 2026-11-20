import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/utils/date_formatter.dart';
import '../models/ai_message_model.dart';
import '../services/text_to_speech_service.dart';
import 'citation_chip.dart';

class ChatBubble extends StatelessWidget {
  final AiMessageModel message;
  final void Function(String query)? onSuggestionTap;

  const ChatBubble({
    super.key,
    required this.message,
    this.onSuggestionTap,
  });

  @override
  Widget build(BuildContext context) {
    if (message.isUser) {
      return _buildUserBubble(context);
    } else {
      return _buildAssistantBubble(context);
    }
  }

  Widget _buildUserBubble(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Flexible(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: const BoxDecoration(
                color: AppColors.primary,
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(18),
                  topRight: Radius.circular(18),
                  bottomLeft: Radius.circular(18),
                  bottomRight: Radius.circular(4),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Color(0x1410264B),
                    blurRadius: 6,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    message.content,
                    style: const TextStyle(
                      fontSize: 14.5,
                      height: 1.4,
                      color: Colors.white,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        DateFormatter.formatTime(message.createdAt),
                        style: TextStyle(
                          fontSize: 10,
                          color: Colors.white.withValues(alpha: 0.7),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        Icons.done_all_rounded,
                        size: 13,
                        color: Colors.white.withValues(alpha: 0.8),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAssistantBubble(BuildContext context) {
    final bool isQuotaNotice = message.id.startsWith('quota_reached_');

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // AI Avatar
          Container(
            width: 32,
            height: 32,
            margin: const EdgeInsets.only(right: 10, top: 2),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: isQuotaNotice
                    ? [const Color(0xFFF59E0B), const Color(0xFFD97706)]
                    : [AppColors.primary, AppColors.accentViolet],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              shape: BoxShape.circle,
            ),
            child: Icon(
              isQuotaNotice ? Icons.workspace_premium_rounded : Icons.auto_awesome,
              size: 17,
              color: Colors.white,
            ),
          ),

          // Message Card
          Flexible(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: isQuotaNotice ? const Color(0xFFFFFBEB) : Colors.white,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(4),
                  topRight: Radius.circular(18),
                  bottomLeft: Radius.circular(18),
                  bottomRight: Radius.circular(18),
                ),
                border: Border.all(
                  color: isQuotaNotice
                      ? const Color(0xFFFDE68A)
                      : AppColors.border,
                ),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x0A000000),
                    blurRadius: 6,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        isQuotaNotice ? 'Usage Quota Reached' : 'Vertex AI Assistant',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: isQuotaNotice
                              ? const Color(0xFFB45309)
                              : AppColors.primary,
                        ),
                      ),
                      Text(
                        DateFormatter.formatTime(message.createdAt),
                        style: const TextStyle(
                          fontSize: 10,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    message.content,
                    style: TextStyle(
                      fontSize: 14.5,
                      height: 1.45,
                      color: isQuotaNotice
                          ? const Color(0xFF78350F)
                          : AppColors.textPrimary,
                    ),
                  ),

                  // Workflow Steps
                  if (message.workflowSteps != null &&
                      message.workflowSteps!.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceMuted,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Row(
                            children: [
                              Icon(Icons.alt_route_rounded,
                                  size: 16, color: AppColors.primary),
                              SizedBox(width: 6),
                              Text(
                                'Recommended Multi-Step Workflow',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          ...message.workflowSteps!.map((step) {
                            final stepNum = step['stepNumber'] ?? 1;
                            final stepName = step['name'] ?? 'Step';
                            final stepDesc = step['description'] ?? '';
                            final route = step['navigationRoute'] as String?;

                            return Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: InkWell(
                                onTap: route != null && route.isNotEmpty
                                    ? () => Navigator.of(context).pushNamed(route)
                                    : null,
                                borderRadius: BorderRadius.circular(8),
                                child: Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(color: AppColors.borderSubtle),
                                  ),
                                  child: Row(
                                    children: [
                                      CircleAvatar(
                                        radius: 11,
                                        backgroundColor: AppColors.primary,
                                        child: Text(
                                          '$stepNum',
                                          style: const TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.bold,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              stepName.toString(),
                                              style: const TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600,
                                                color: AppColors.textPrimary,
                                              ),
                                            ),
                                            if (stepDesc.isNotEmpty)
                                              Text(
                                                stepDesc.toString(),
                                                style: const TextStyle(
                                                  fontSize: 11,
                                                  color: AppColors.textSecondary,
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                      if (route != null && route.isNotEmpty)
                                        const Icon(
                                          Icons.chevron_right_rounded,
                                          size: 18,
                                          color: AppColors.primary,
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          }),
                        ],
                      ),
                    ),
                  ],

                  // Direct Action Navigation Route Button
                  if (message.navigationRoute != null &&
                      message.navigationRoute!.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    ElevatedButton.icon(
                      onPressed: () {
                        Navigator.of(context).pushNamed(message.navigationRoute!);
                      },
                      icon: Icon(
                        message.navigationRoute == '/subscription/upgrade'
                            ? Icons.star_rounded
                            : Icons.launch_rounded,
                        size: 16,
                        color: Colors.white,
                      ),
                      label: Text(
                        message.navigationRoute == '/subscription/upgrade'
                            ? 'Upgrade to Vertex Pro (₹49/mo)'
                            : 'Open Tool & Start Processing',
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor:
                            message.navigationRoute == '/subscription/upgrade'
                                ? const Color(0xFF6C35E8)
                                : AppColors.primary,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 8),
                        elevation: 0,
                      ),
                    ),
                  ],

                  // Clarification Questions / Suggested Prompts
                  if (message.clarificationQuestions != null &&
                      message.clarificationQuestions!.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    const Text(
                      'Suggested options:',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: message.clarificationQuestions!.map((question) {
                        return ActionChip(
                          avatar: const Icon(Icons.help_outline_rounded,
                              size: 14, color: AppColors.primary),
                          label: Text(
                            question,
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: AppColors.primary,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          backgroundColor: AppColors.surfaceMuted,
                          side: const BorderSide(color: AppColors.border),
                          onPressed: () {
                            onSuggestionTap?.call(question);
                          },
                        );
                      }).toList(),
                    ),
                  ],

                  // Citation Badges
                  if (message.citations.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    const Divider(height: 1, color: AppColors.borderSubtle),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: message.citations.map((c) {
                        return CitationChip(citation: c);
                      }).toList(),
                    ),
                  ],

                  // Message Actions Footer (Timestamp, Copy, Share, Read Aloud TTS)
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Text(
                        DateFormatter.formatTime(message.createdAt),
                        style: const TextStyle(
                          fontSize: 10,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const Spacer(),
                      // Copy Response
                      IconButton(
                        icon: const Icon(Icons.copy_rounded, size: 14, color: AppColors.textSecondary),
                        tooltip: 'Copy response',
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: message.content));
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Response copied to clipboard'),
                              duration: Duration(seconds: 2),
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                        },
                      ),
                      // Share Response
                      IconButton(
                        icon: const Icon(Icons.share_outlined, size: 14, color: AppColors.textSecondary),
                        tooltip: 'Share response',
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                        onPressed: () {
                          SharePlus.instance.share(
                            ShareParams(text: message.content, subject: 'Vertex AI Document Assistant'),
                          );
                        },
                      ),
                      // Read Aloud (TTS)
                      StreamBuilder<String?>(
                        stream: TextToSpeechService().messageIdStream,
                        builder: (context, snapshot) {
                          final isCurrent = snapshot.data == message.id;
                          final isPlaying = isCurrent && TextToSpeechService().isPlaying;
                          return IconButton(
                            icon: Icon(
                              isPlaying ? Icons.pause_circle_rounded : Icons.volume_up_rounded,
                              size: 16,
                              color: isPlaying ? AppColors.emeraldGreen : AppColors.textSecondary,
                            ),
                            tooltip: isPlaying ? 'Pause reading' : 'Read aloud',
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                            onPressed: () {
                              TextToSpeechService().speak(message.content, messageId: message.id);
                            },
                          );
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
