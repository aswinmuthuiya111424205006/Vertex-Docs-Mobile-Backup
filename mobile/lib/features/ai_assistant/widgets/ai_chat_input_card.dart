import 'package:flutter/material.dart';

import 'package:vertexdoxs/core/theme/ai_agent_theme.dart';
import 'package:vertexdoxs/core/utils/file_utils.dart';
import 'package:vertexdoxs/features/documents/models/document_model.dart';

/// Prominent rounded chat input for Vertex Docs AI Agent Home Screen.
class AiChatInputCard extends StatelessWidget {
  final TextEditingController controller;
  final DocumentModel? attachedDocument;
  final String? attachedFileName;
  final int attachedFileSize;
  final bool isSending;
  final bool isRecording;
  final VoidCallback onAttachTap;
  final VoidCallback onDetachTap;
  final VoidCallback? onMicTap;
  final ValueChanged<String> onSend;

  const AiChatInputCard({
    super.key,
    required this.controller,
    this.attachedDocument,
    this.attachedFileName,
    this.attachedFileSize = 0,
    this.isSending = false,
    this.isRecording = false,
    required this.onAttachTap,
    required this.onDetachTap,
    this.onMicTap,
    required this.onSend,
  });

  bool get hasAttachment =>
      attachedDocument != null ||
      (attachedFileName != null && attachedFileName!.isNotEmpty);

  void _handleSend(BuildContext context) {
    final text = controller.text.trim();
    if (text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Please enter a question or instruction.'),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(milliseconds: 1800),
          backgroundColor: AiAgentTheme.deepEmerald,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      );
      return;
    }
    onSend(text);
  }

  @override
  Widget build(BuildContext context) {
    final fileName =
        attachedFileName ?? attachedDocument?.title ?? 'document.pdf';

    return Container(
      decoration: BoxDecoration(
        color: AiAgentTheme.cardSurface(context),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: hasAttachment
              ? AiAgentTheme.primaryGreen.withValues(alpha: 0.5)
              : AiAgentTheme.border(context),
          width: hasAttachment ? 1.4 : 1.0,
        ),
        boxShadow: AiAgentTheme.softShadow(context),
      ),
      padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Attached Document Indicator (if document is selected)
          if (hasAttachment) ...[
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: AiAgentTheme.lightGreen.withValues(alpha: 0.7),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: AiAgentTheme.primaryGreen.withValues(alpha: 0.25),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: AiAgentTheme.primaryGreen,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Icon(
                      Icons.picture_as_pdf_rounded,
                      size: 14,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '$fileName ${attachedFileSize > 0 ? "• ${FileUtils.formatBytes(attachedFileSize)}" : ""}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AiAgentTheme.deepEmerald,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  InkWell(
                    onTap: onDetachTap,
                    borderRadius: BorderRadius.circular(12),
                    child: Padding(
                      padding: const EdgeInsets.all(4.0),
                      child: Icon(
                        Icons.close_rounded,
                        size: 16,
                        color: AiAgentTheme.deepEmerald.withValues(alpha: 0.8),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          // Text Field and Action Buttons Row
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              // Attachment Button (Paperclip)
              InkWell(
                onTap: onAttachTap,
                borderRadius: BorderRadius.circular(20),
                child: Padding(
                  padding: const EdgeInsets.all(8.0),
                  child: Icon(
                    Icons.attach_file_rounded,
                    color: hasAttachment
                        ? AiAgentTheme.primaryGreen
                        : AiAgentTheme.secondaryText(context),
                    size: 22,
                  ),
                ),
              ),

              const SizedBox(width: 4),

              // Expandable Multiline Text Input
              Expanded(
                child: TextField(
                  controller: controller,
                  maxLines: 4,
                  minLines: 1,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _handleSend(context),
                  style: TextStyle(
                    fontSize: 14,
                    color: AiAgentTheme.primaryText(context),
                  ),
                  decoration: InputDecoration(
                    hintText: 'Ask anything or give a task...',
                    hintStyle: TextStyle(
                      fontSize: 13,
                      color: AiAgentTheme.secondaryText(context)
                          .withValues(alpha: 0.8),
                    ),
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      vertical: 10,
                      horizontal: 4,
                    ),
                  ),
                ),
              ),

              const SizedBox(width: 4),

              // Microphone Button (if supported)
              if (onMicTap != null)
                InkWell(
                  onTap: onMicTap,
                  borderRadius: BorderRadius.circular(20),
                  child: Container(
                    width: 36,
                    height: 36,
                    margin: const EdgeInsets.only(right: 4),
                    decoration: BoxDecoration(
                      color: isRecording
                          ? const Color(0xFFEF4444).withValues(alpha: 0.15)
                          : Colors.transparent,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      isRecording ? Icons.mic_rounded : Icons.mic_none_rounded,
                      color: isRecording
                          ? const Color(0xFFEF4444)
                          : AiAgentTheme.secondaryText(context),
                      size: 22,
                    ),
                  ),
                ),

              const SizedBox(width: 4),

              // Send Action Button
              isSending
                  ? Container(
                      width: 40,
                      height: 40,
                      padding: const EdgeInsets.all(10),
                      child: const CircularProgressIndicator(
                        strokeWidth: 2.4,
                        color: AiAgentTheme.primaryGreen,
                      ),
                    )
                  : InkWell(
                      onTap: () => _handleSend(context),
                      borderRadius: BorderRadius.circular(20),
                      child: Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          gradient: AiAgentTheme.glowGradient,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: AiAgentTheme.primaryGreen.withValues(
                                alpha: 0.35,
                              ),
                              blurRadius: 8,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: const Icon(
                          Icons.arrow_upward_rounded,
                          color: Colors.white,
                          size: 20,
                        ),
                      ),
                    ),
            ],
          ),
        ],
      ),
    );
  }
}
