import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../models/ai_summary_model.dart';
import '../services/ai_intelligence_api_service.dart';

class _QaTurn {
  final String question;
  final AskDocumentResult? result;
  final String? error;
  final bool isLoading;

  const _QaTurn({
    required this.question,
    this.result,
    this.error,
    this.isLoading = false,
  });
}

class AskAiDocumentScreen extends StatefulWidget {
  final String documentTitle;
  final String? jobId;
  final List<ExtractedPdfPage> pages;

  const AskAiDocumentScreen({
    super.key,
    required this.documentTitle,
    this.jobId,
    required this.pages,
  });

  @override
  State<AskAiDocumentScreen> createState() => _AskAiDocumentScreenState();
}

class _AskAiDocumentScreenState extends State<AskAiDocumentScreen> {
  final TextEditingController _questionController = TextEditingController();
  final List<_QaTurn> _turns = [];

  static const List<String> _suggestions = [
    'Explain chapter 2.',
    'What are the important points?',
    'Find all definitions.',
    'Explain this topic in simple English.',
  ];

  @override
  void dispose() {
    _questionController.dispose();
    super.dispose();
  }

  Future<void> _ask([String? preset]) async {
    final q = (preset ?? _questionController.text).trim();
    if (q.isEmpty) return;
    if (preset == null) _questionController.clear();

    setState(() {
      _turns.add(_QaTurn(question: q, isLoading: true));
    });
    final idx = _turns.length - 1;

    try {
      final res = await AiIntelligenceApiService.askAboutDocument(
        question: q,
        jobId: widget.jobId,
        documentTitle: widget.documentTitle,
        pages: widget.pages,
      );
      if (!mounted) return;
      setState(() {
        _turns[idx] = _QaTurn(question: q, result: res);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _turns[idx] = _QaTurn(
          question: q,
          error: e.toString().replaceFirst('Exception: ', ''),
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Ask AI about Document',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
            Text(
              widget.documentTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                color: AppColors.textSecondaryColor(context),
              ),
            ),
          ],
        ),
        backgroundColor: AppColors.surfaceColor(context),
        foregroundColor: AppColors.textColor(context),
        elevation: 0.5,
      ),
      body: Column(
        children: [
          if (_turns.isEmpty)
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: AppColors.primary.withValues(alpha: 0.25),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.question_answer_rounded,
                            color: AppColors.primary,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'Ask any question grounded in the extracted pages. Answers include source page citations.',
                              style: TextStyle(
                                fontSize: 13,
                                color: AppColors.textColor(context),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      'Suggested Questions',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textColor(context),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: _suggestions
                          .map(
                            (s) => ActionChip(
                              label: Text(s),
                              onPressed: () => _ask(s),
                              backgroundColor: AppColors.surfaceCardColor(
                                context,
                              ),
                              side: BorderSide(
                                color: AppColors.borderColor(context),
                              ),
                            ),
                          )
                          .toList(),
                    ),
                  ],
                ),
              ),
            )
          else
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: _turns.length,
                itemBuilder: (ctx, idx) {
                  final turn = _turns[idx];
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Align(
                          alignment: Alignment.centerRight,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.primary,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Text(
                              turn.question,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceCardColor(context),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: AppColors.borderColor(context),
                            ),
                          ),
                          child: turn.isLoading
                              ? const Row(
                                  children: [
                                    SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: AppColors.primary,
                                      ),
                                    ),
                                    SizedBox(width: 10),
                                    Text('Searching document context...'),
                                  ],
                                )
                              : turn.error != null
                              ? Text(
                                  turn.error!,
                                  style: const TextStyle(
                                    color: AppColors.error,
                                  ),
                                )
                              : Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (!turn.result!.foundInDocument)
                                      Container(
                                        margin: const EdgeInsets.only(
                                          bottom: 8,
                                        ),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: Colors.amber.withValues(
                                            alpha: 0.15,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                        ),
                                        child: const Text(
                                          'Not found in extracted document',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w600,
                                            color: Colors.orange,
                                          ),
                                        ),
                                      ),
                                    SelectableText(
                                      turn.result!.answer,
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        height: 1.45,
                                        color: AppColors.textColor(context),
                                      ),
                                    ),
                                    if (turn.result!.citations.isNotEmpty) ...[
                                      const SizedBox(height: 10),
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 6,
                                        children: turn.result!.citations
                                            .map(
                                              (c) => Chip(
                                                visualDensity:
                                                    VisualDensity.compact,
                                                backgroundColor: AppColors
                                                    .primary
                                                    .withValues(alpha: 0.1),
                                                label: Text(
                                                  'Page ${c.page}',
                                                  style: const TextStyle(
                                                    fontSize: 11.5,
                                                    color: AppColors.primary,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                              ),
                                            )
                                            .toList(),
                                      ),
                                    ],
                                  ],
                                ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              decoration: BoxDecoration(
                color: AppColors.surfaceColor(context),
                border: Border(
                  top: BorderSide(color: AppColors.borderColor(context)),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _questionController,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _ask(),
                      decoration: InputDecoration(
                        hintText: 'Ask a question about this PDF...',
                        filled: true,
                        fillColor: AppColors.backgroundColor(context),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(
                            color: AppColors.borderColor(context),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    onPressed: () => _ask(),
                    style: IconButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                    ),
                    icon: const Icon(Icons.send_rounded),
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
