import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/theme/ai_agent_theme.dart';
import '../../../core/utils/date_formatter.dart';
import '../models/ai_message_model.dart';
import '../providers/ai_assistant_provider.dart';
import '../services/text_to_speech_service.dart';
import 'citation_chip.dart';

class ChatBubble extends StatelessWidget {
  final AiMessageModel message;
  final void Function(String query)? onSuggestionTap;
  final void Function(AiMessageModel message)? onRegenerate;

  const ChatBubble({
    super.key,
    required this.message,
    this.onSuggestionTap,
    this.onRegenerate,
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bubbleColor = isDark
        ? const Color(0xFF00C853)
        : const Color(0xFFDCFCE7);
    final borderColor = isDark
        ? const Color(0xFF39FF00).withValues(alpha: 0.35)
        : const Color(0xFFBBF7D0);
    final textColor = isDark ? Colors.white : const Color(0xFF052E16);
    final metaColor = isDark
        ? Colors.white.withValues(alpha: 0.85)
        : const Color(0xFF166534);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Flexible(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: bubbleColor,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(18),
                  topRight: Radius.circular(18),
                  bottomLeft: Radius.circular(18),
                  bottomRight: Radius.circular(4),
                ),
                border: Border.all(color: borderColor, width: 1.0),
                boxShadow: [
                  BoxShadow(
                    color: isDark
                        ? const Color(0xFF00C853).withValues(alpha: 0.25)
                        : const Color(0x0C003B20),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    message.content,
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.35,
                      color: textColor,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        DateFormatter.formatTime(message.createdAt),
                        style: TextStyle(fontSize: 10, color: metaColor),
                      ),
                      const SizedBox(width: 4),
                      Icon(Icons.done_all_rounded, size: 13, color: metaColor),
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
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // JM AI Avatar
          Container(
            width: 34,
            height: 34,
            margin: const EdgeInsets.only(right: 10, top: 2),
            decoration: BoxDecoration(
              gradient: isQuotaNotice
                  ? const LinearGradient(
                      colors: [Color(0xFFF59E0B), Color(0xFFD97706)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    )
                  : const LinearGradient(
                      colors: [AiAgentTheme.primaryGreen, Color(0xFF00963E)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color:
                      (isQuotaNotice
                              ? const Color(0xFFF59E0B)
                              : AiAgentTheme.primaryGreen)
                          .withValues(alpha: 0.3),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Icon(
              isQuotaNotice
                  ? Icons.workspace_premium_rounded
                  : Icons.auto_awesome_rounded,
              size: 18,
              color: Colors.white,
            ),
          ),

          // Message Card
          Flexible(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 11),
              decoration: BoxDecoration(
                color: isQuotaNotice
                    ? (isDark
                          ? const Color(0xFF2D2005)
                          : const Color(0xFFFFFBEB))
                    : (isDark ? const Color(0xFF102419) : AiAgentTheme.white),
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(4),
                  topRight: Radius.circular(18),
                  bottomLeft: Radius.circular(18),
                  bottomRight: Radius.circular(18),
                ),
                border: Border.all(
                  color: isQuotaNotice
                      ? const Color(0xFFFDE68A)
                      : (isDark
                            ? const Color(0xFF1E3D2B)
                            : const Color(0xFFE2ECE5)),
                ),
                boxShadow: [
                  BoxShadow(
                    color: isDark
                        ? Colors.black.withValues(alpha: 0.4)
                        : const Color(0x0C000000),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Text(
                            isQuotaNotice
                                ? 'Usage Quota Reached'
                                : 'Vertex Docs AI',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: isQuotaNotice
                                  ? const Color(0xFFB45309)
                                  : (isDark
                                        ? AiAgentTheme.neonGreen
                                        : AiAgentTheme.primaryGreen),
                            ),
                          ),
                          if (message.modelName != null && !isQuotaNotice) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 1.5,
                              ),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? const Color(0xFF1E2E24)
                                    : const Color(0xFFE9F8EE),
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(
                                  color: AiAgentTheme.primaryGreen.withValues(
                                    alpha: 0.3,
                                  ),
                                ),
                              ),
                              child: Text(
                                message.modelName!,
                                style: TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w700,
                                  color: isDark
                                      ? AiAgentTheme.neonGreen
                                      : AiAgentTheme.primaryGreen,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      Text(
                        DateFormatter.formatTime(message.createdAt),
                        style: TextStyle(
                          fontSize: 10,
                          color: isDark
                              ? const Color(0xFF8B9E93)
                              : AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),

                  // Thinking Process (Qwen3 / Reasoning)
                  if (message.thinking != null &&
                      message.thinking!.trim().isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Theme(
                      data: Theme.of(context)
                          .copyWith(dividerColor: Colors.transparent),
                      child: Material(
                        color: Colors.transparent,
                        child: ExpansionTile(
                          tilePadding: EdgeInsets.zero,
                          dense: true,
                          title: Row(
                            children: [
                              Icon(
                                Icons.psychology_outlined,
                                size: 15,
                                color: isDark
                                    ? AiAgentTheme.neonGreen
                                    : AiAgentTheme.primaryGreen,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                'Thinking Process',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: isDark
                                      ? AiAgentTheme.neonGreen
                                      : AiAgentTheme.primaryGreen,
                                ),
                              ),
                            ],
                          ),
                          children: [
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(8),
                              margin: const EdgeInsets.only(bottom: 6),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? const Color(0xFF09120D)
                                    : const Color(0xFFF7FAF8),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: isDark
                                      ? AiAgentTheme.deepGreen
                                      : const Color(0xFFDFE9E1),
                                ),
                              ),
                              child: Text(
                                message.thinking!.trim(),
                                style: TextStyle(
                                  fontSize: 11,
                                  fontFamily: 'monospace',
                                  color: isDark
                                      ? const Color(0xFFCCCCCC)
                                      : AppColors.textSecondary,
                                  height: 1.35,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],

                  const SizedBox(height: 6),
                  if (message.content.isNotEmpty)
                    Text(
                      message.content,
                      style: TextStyle(
                        fontSize: 14.5,
                        height: 1.45,
                        color: isQuotaNotice
                            ? const Color(0xFF78350F)
                            : (isDark ? Colors.white : AiAgentTheme.black),
                      ),
                    ),

                  // Streaming Indicator
                  if (message.isStreaming) ...[
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        const SizedBox(
                          width: 11,
                          height: 11,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AiAgentTheme.primaryGreen,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          message.content.isEmpty
                              ? 'Thinking...'
                              : 'Generating...',
                          style: TextStyle(
                            fontSize: 11,
                            fontStyle: FontStyle.italic,
                            color: isDark
                                ? const Color(0xFF9EABA2)
                                : AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ],

                  // Workflow Steps
                  if (message.workflowSteps != null &&
                      message.workflowSteps!.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF09120D)
                            : const Color(0xFFF7FAF8),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isDark
                              ? AiAgentTheme.deepGreen
                              : const Color(0xFFDFE9E1),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                Icons.alt_route_rounded,
                                size: 16,
                                color: isDark
                                    ? AiAgentTheme.neonGreen
                                    : AiAgentTheme.primaryGreen,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'Recommended Multi-Step Workflow',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: isDark
                                      ? Colors.white
                                      : AppColors.textPrimary,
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
                                    ? () =>
                                          Navigator.of(context).pushNamed(route)
                                    : null,
                                borderRadius: BorderRadius.circular(8),
                                child: Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: isDark
                                        ? const Color(0xFF14231A)
                                        : Colors.white,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: isDark
                                          ? AiAgentTheme.deepGreen
                                          : const Color(0xFFE2ECE5),
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      CircleAvatar(
                                        radius: 11,
                                        backgroundColor:
                                            AiAgentTheme.primaryGreen,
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
                                              style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600,
                                                color: isDark
                                                    ? Colors.white
                                                    : AppColors.textPrimary,
                                              ),
                                            ),
                                            if (stepDesc.isNotEmpty)
                                              Text(
                                                stepDesc.toString(),
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  color: isDark
                                                      ? const Color(0xFF9EABA2)
                                                      : AppColors.textSecondary,
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                      if (route != null && route.isNotEmpty)
                                        const Icon(
                                          Icons.chevron_right_rounded,
                                          size: 18,
                                          color: AiAgentTheme.primaryGreen,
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
                      message.navigationRoute!.isNotEmpty &&
                      message.convertedFilePath == null) ...[
                    const SizedBox(height: 10),
                    ElevatedButton.icon(
                      onPressed: () {
                        Navigator.of(context)
                            .pushNamed(message.navigationRoute!);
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
                            : AiAgentTheme.primaryGreen,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        elevation: 0,
                      ),
                    ),
                  ],

                  // Live Tool Execution Card (Multi-Stage Live Progress)
                  if (message.executionStage != null ||
                      message.status == 'PROCESSING') ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF09120D)
                            : const Color(0xFFF7FAF8),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: AiAgentTheme.primaryGreen.withValues(
                            alpha: 0.4,
                          ),
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: AiAgentTheme.primaryGreen.withValues(
                              alpha: 0.08,
                            ),
                            blurRadius: 10,
                            offset: const Offset(0, 3),
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(6),
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? const Color(0xFF14231A)
                                      : const Color(0xFFE9F8EE),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: const Icon(
                                  Icons.transform_rounded,
                                  color: AiAgentTheme.primaryGreen,
                                  size: 18,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  message.toolCall?['toolName']?.toString() ??
                                      message.toolCall?['label']?.toString() ??
                                      'PDF to Word Conversion',
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                    color: AiAgentTheme.primaryGreen,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          // Real honest indeterminate progress indicator connected to actual execution stage
                          ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: LinearProgressIndicator(
                              backgroundColor: isDark
                                  ? const Color(0xFF162E20)
                                  : const Color(0xFFE2ECE5),
                              valueColor: const AlwaysStoppedAnimation<Color>(
                                AiAgentTheme.primaryGreen,
                              ),
                              minHeight: 4,
                            ),
                          ),
                          const SizedBox(height: 10),
                          _buildStageItem(
                            'Preparing file',
                            isDone: true,
                            isDark: isDark,
                          ),
                          const SizedBox(height: 5),
                          _buildStageItem(
                            'Processing with Vertex Docs',
                            isDone:
                                message.executionStage !=
                                    'Preparing input file' &&
                                message.executionStage !=
                                    'Processing document structure',
                            isCurrent:
                                message.executionStage ==
                                'Processing document structure',
                            isDark: isDark,
                          ),
                          const SizedBox(height: 5),
                          _buildStageItem(
                            'Generating output',
                            isCurrent:
                                message.executionStage ==
                                    'Generating final output' ||
                                message.executionStage ==
                                    'Writing converted file',
                            isDark: isDark,
                          ),
                        ],
                      ),
                    ),
                  ],

                  // Tool Call Suggestion Card (Awaiting user trigger)
                  if (message.toolCall != null &&
                      message.convertedFilePath == null &&
                      message.executionStage == null &&
                      message.status != 'PROCESSING') ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF09120D)
                            : const Color(0xFFF7FAF8),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: AiAgentTheme.primaryGreen.withValues(
                            alpha: 0.4,
                          ),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.build_circle_rounded,
                                size: 18,
                                color: AiAgentTheme.primaryGreen,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  message.toolCall!['label']?.toString() ??
                                      'Recommended Tool',
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                    color: AiAgentTheme.primaryGreen,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          ElevatedButton.icon(
                            onPressed: () {
                              final toolId =
                                  message.toolCall!['toolId']?.toString() ?? '';
                              context
                                  .read<AiAssistantProvider>()
                                  .executeConversion(toolId: toolId);
                            },
                            icon: const Icon(
                              Icons.play_arrow_rounded,
                              size: 16,
                              color: Colors.white,
                            ),
                            label: Text(
                              message.toolCall!['toolName'] != null
                                  ? 'Execute ${message.toolCall!['toolName']}'
                                  : 'Convert Now',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AiAgentTheme.primaryGreen,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 8,
                              ),
                              elevation: 0,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],

                  // Completed File Card
                  if (message.convertedFilePath != null) ...[
                    const SizedBox(height: 10),
                    _buildCompletedFileCard(context, isDark: isDark),
                  ],

                  // Clarification Questions / Suggested Prompts
                  if (message.clarificationQuestions != null &&
                      message.clarificationQuestions!.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(
                      'Suggested options:',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: isDark
                            ? const Color(0xFF9EABA2)
                            : AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: message.clarificationQuestions!.map((question) {
                        return ActionChip(
                          avatar: const Icon(
                            Icons.help_outline_rounded,
                            size: 14,
                            color: AiAgentTheme.primaryGreen,
                          ),
                          label: Text(
                            question,
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: AiAgentTheme.primaryGreen,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          backgroundColor: isDark
                              ? const Color(0xFF09120D)
                              : const Color(0xFFE9F8EE),
                          side: BorderSide(
                            color: AiAgentTheme.primaryGreen.withValues(
                              alpha: 0.3,
                            ),
                          ),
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
                    Divider(
                      height: 1,
                      color: isDark
                          ? AiAgentTheme.deepGreen
                          : const Color(0xFFDFE9E1),
                    ),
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
                        style: TextStyle(
                          fontSize: 10,
                          color: isDark
                              ? const Color(0xFF718078)
                              : AppColors.textSecondary,
                        ),
                      ),
                      const Spacer(),
                      // Copy Response
                      IconButton(
                        icon: Icon(
                          Icons.copy_rounded,
                          size: 14,
                          color: isDark
                              ? const Color(0xFF9EABA2)
                              : AppColors.textSecondary,
                        ),
                        tooltip: 'Copy response',
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 28,
                          minHeight: 28,
                        ),
                        onPressed: () {
                          Clipboard.setData(
                            ClipboardData(text: message.content),
                          );
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Response copied to clipboard'),
                              duration: Duration(seconds: 2),
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                        },
                      ),
                      // Regenerate / Retry Response
                      if (onRegenerate != null)
                        IconButton(
                          icon: Icon(
                            Icons.refresh_rounded,
                            size: 15,
                            color: isDark
                                ? const Color(0xFF9EABA2)
                                : AppColors.textSecondary,
                          ),
                          tooltip: 'Regenerate response',
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                            minWidth: 28,
                            minHeight: 28,
                          ),
                          onPressed: () => onRegenerate!(message),
                        ),
                      // Share Response
                      IconButton(
                        icon: Icon(
                          Icons.share_outlined,
                          size: 14,
                          color: isDark
                              ? const Color(0xFF9EABA2)
                              : AppColors.textSecondary,
                        ),
                        tooltip: 'Share response',
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 28,
                          minHeight: 28,
                        ),
                        onPressed: () {
                          SharePlus.instance.share(
                            ShareParams(
                              text: message.content,
                              subject: 'Vertex Docs AI',
                            ),
                          );
                        },
                      ),
                      // Read Aloud (TTS)
                      StreamBuilder<String?>(
                        stream: TextToSpeechService().messageIdStream,
                        builder: (context, snapshot) {
                          final isCurrent = snapshot.data == message.id;
                          final isPlaying =
                              isCurrent && TextToSpeechService().isPlaying;
                          return IconButton(
                            icon: Icon(
                              isPlaying
                                  ? Icons.pause_circle_rounded
                                  : Icons.volume_up_rounded,
                              size: 16,
                              color: isPlaying
                                  ? AiAgentTheme.primaryGreen
                                  : (isDark
                                        ? const Color(0xFF9EABA2)
                                        : AppColors.textSecondary),
                            ),
                            tooltip: isPlaying ? 'Pause reading' : 'Read aloud',
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 28,
                              minHeight: 28,
                            ),
                            onPressed: () {
                              TextToSpeechService().speak(
                                message.content,
                                messageId: message.id,
                              );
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

  Widget _buildStageItem(
    String label, {
    bool isDone = false,
    bool isCurrent = false,
    bool isDark = false,
  }) {
    return Row(
      children: [
        if (isDone)
          const Icon(
            Icons.check_circle_rounded,
            color: AiAgentTheme.primaryGreen,
            size: 14,
          )
        else if (isCurrent)
          const SizedBox(
            width: 13,
            height: 13,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: AiAgentTheme.primaryGreen,
            ),
          )
        else
          Icon(
            Icons.radio_button_unchecked_rounded,
            color: isDark ? const Color(0xFF5B6B60) : AppColors.textSecondary,
            size: 14,
          ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: isCurrent ? FontWeight.bold : FontWeight.w500,
              color: isCurrent || isDone
                  ? (isDark ? Colors.white : const Color(0xFF14231A))
                  : (isDark
                        ? const Color(0xFF718078)
                        : AppColors.textSecondary),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCompletedFileCard(BuildContext context, {bool isDark = false}) {
    final path = message.convertedFilePath!;
    final fileName = path.split(RegExp(r'[\\/]')).last;
    final file = File(path);
    final sizeBytes =
        message.fileSizeBytes ?? (file.existsSync() ? file.lengthSync() : 0);
    final formattedSize = _formatBytes(sizeBytes);
    final ext = fileName.contains('.')
        ? fileName.split('.').last.toUpperCase()
        : 'DOCUMENT';

    final origSize = message.toolCall?['originalSize'] as int?;
    final reduction = message.toolCall?['reductionPercentage'] as double?;
    final toolName = message.toolCall?['toolName']?.toString() ?? '';
    final isCompression = toolName.contains('Compress') || reduction != null;
    final heading = isCompression
        ? 'Compression completed'
        : 'Conversion completed';

    String formatName = '$ext Document';
    if (ext == 'DOCX' || ext == 'DOC') formatName = 'Word Document';
    if (ext == 'XLSX' || ext == 'XLS') formatName = 'Excel Spreadsheet';
    if (ext == 'PPTX' || ext == 'PPT') formatName = 'PowerPoint Presentation';
    if (ext == 'PDF') formatName = 'PDF Document';
    if (ext == 'TXT') formatName = 'Plain Text File';
    if (ext == 'MD') formatName = 'Markdown Document';

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF09120D) : const Color(0xFFF7FAF8),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: AiAgentTheme.primaryGreen.withValues(alpha: 0.45),
        ),
        boxShadow: [
          BoxShadow(
            color: AiAgentTheme.primaryGreen.withValues(alpha: 0.08),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.check_circle_rounded,
                size: 16,
                color: AiAgentTheme.primaryGreen,
              ),
              const SizedBox(width: 6),
              Text(
                heading,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: AiAgentTheme.primaryGreen,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            fileName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: isDark ? Colors.white : const Color(0xFF14231A),
            ),
          ),
          if (isCompression && origSize != null && origSize > 0) ...[
            const SizedBox(height: 3),
            Text(
              'Original: ${_formatBytes(origSize)}  →  Output: $formattedSize',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: isDark
                    ? const Color(0xFF9EABA2)
                    : const Color(0xFF5E7366),
              ),
            ),
            if (reduction != null && reduction > 0)
              Text(
                'Saved: ${reduction.toStringAsFixed(1)}%',
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: AiAgentTheme.primaryGreen,
                ),
              ),
          ] else ...[
            const SizedBox(height: 2),
            Text(
              '$formatName · $formattedSize',
              style: TextStyle(
                fontSize: 11,
                color: isDark
                    ? const Color(0xFF9EABA2)
                    : const Color(0xFF5E7366),
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
          const SizedBox(height: 10),
          // Wrap ensures NO RenderFlex overflow on any mobile screen width
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              // Open File
              OutlinedButton.icon(
                onPressed: () async {
                  if (file.existsSync()) {
                    await OpenFilex.open(path);
                  } else {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('File not found on device')),
                    );
                  }
                },
                icon: const Icon(
                  Icons.visibility_rounded,
                  size: 14,
                  color: AiAgentTheme.primaryGreen,
                ),
                label: const Text(
                  'Open File',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: AiAgentTheme.primaryGreen,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: AiAgentTheme.primaryGreen),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  minimumSize: const Size(60, 32),
                ),
              ),
              // Download
              OutlinedButton.icon(
                onPressed: () => _downloadFile(context, path),
                icon: const Icon(
                  Icons.download_rounded,
                  size: 14,
                  color: AiAgentTheme.primaryGreen,
                ),
                label: const Text(
                  'Download',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: AiAgentTheme.primaryGreen,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: AiAgentTheme.primaryGreen),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  minimumSize: const Size(70, 32),
                ),
              ),
              // Share
              ElevatedButton.icon(
                onPressed: () {
                  if (file.existsSync()) {
                    SharePlus.instance.share(
                      ShareParams(
                        files: [XFile(path)],
                        text: 'Created with JM Vertex Docs Mobile',
                      ),
                    );
                  }
                },
                icon: const Icon(
                  Icons.share_rounded,
                  size: 14,
                  color: Colors.white,
                ),
                label: const Text(
                  'Share',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AiAgentTheme.primaryGreen,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  minimumSize: const Size(60, 32),
                  elevation: 0,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _downloadFile(BuildContext context, String filePath) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(
              Icons.check_circle_outline_rounded,
              color: Colors.white,
              size: 16,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Saved to Local Vault: ${filePath.split(RegExp(r"[\\/]")).last}',
                style: const TextStyle(fontSize: 12),
              ),
            ),
          ],
        ),
        backgroundColor: AiAgentTheme.primaryGreen,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}
