import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:pdf/pdf.dart' as pdf;
import 'package:pdf/widgets.dart' as pw;
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/jm_editor_theme.dart';

/// Reusable rendered Markdown body using Vertex Docs light theme styling.
class MarkdownPreviewBody extends StatelessWidget {
  final String markdown;
  final double fontSize;

  const MarkdownPreviewBody({
    super.key,
    required this.markdown,
    this.fontSize = 15.0,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Colors.white,
      child: Markdown(
        data: markdown,
        selectable: true,
        padding: const EdgeInsets.all(16),
        onTapLink: (_, href, _) async {
          if (href == null || href.isEmpty) return;
          final uri = Uri.tryParse(href);
          if (uri != null) {
            await launchUrl(uri, mode: LaunchMode.externalApplication);
          }
        },
        styleSheet: MarkdownStyleSheet(
          p: TextStyle(
            fontSize: fontSize,
            color: const Color(0xFF1E293B),
            height: 1.55,
          ),
          h1: TextStyle(
            fontSize: fontSize + 10,
            fontWeight: FontWeight.w800,
            color: JmEditorTheme.forestGreen,
          ),
          h2: TextStyle(
            fontSize: fontSize + 6,
            fontWeight: FontWeight.w700,
            color: const Color(0xFF0F172A),
          ),
          h3: TextStyle(
            fontSize: fontSize + 3,
            fontWeight: FontWeight.w700,
            color: const Color(0xFF1E293B),
          ),
          code: TextStyle(
            fontFamily: 'monospace',
            fontSize: fontSize - 1,
            backgroundColor: const Color(0xFFF1F5F9),
            color: const Color(0xFF0F766E),
          ),
          codeblockDecoration: BoxDecoration(
            color: const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          blockquoteDecoration: const BoxDecoration(
            color: Color(0xFFF0FDF4),
            border: Border(
              left: BorderSide(color: JmEditorTheme.forestGreen, width: 4),
            ),
          ),
          tableBorder: TableBorder.all(color: const Color(0xFFCBD5E1)),
          tableHead: const TextStyle(
            fontWeight: FontWeight.w700,
            color: Color(0xFF0F172A),
          ),
        ),
      ),
    );
  }
}

/// Standalone Markdown Preview screen with PDF export support.
class MarkdownPreviewScreen extends StatelessWidget {
  final String title;
  final String markdown;

  const MarkdownPreviewScreen({
    super.key,
    required this.title,
    required this.markdown,
  });

  /// Exports [text] to a multi-page PDF document.
  static Future<Uint8List> exportTextToPdfBytes({
    required String title,
    required String text,
  }) async {
    final doc = pw.Document();
    final lines = text.split('\n');
    const linesPerPage = 42;

    for (int i = 0; i < lines.length; i += linesPerPage) {
      final chunk = lines.sublist(i, (i + linesPerPage).clamp(0, lines.length));
      doc.addPage(
        pw.Page(
          pageFormat: pdf.PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(36),
          build: (_) => pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              if (i == 0) ...[
                pw.Text(
                  title,
                  style: pw.TextStyle(
                    fontSize: 16,
                    fontWeight: pw.FontWeight.bold,
                    color: const pdf.PdfColor(0.11, 0.26, 0.20),
                  ),
                ),
                pw.SizedBox(height: 10),
                pw.Divider(),
                pw.SizedBox(height: 8),
              ],
              for (final line in chunk)
                pw.Padding(
                  padding: const pw.EdgeInsets.only(bottom: 3),
                  child: pw.Text(
                    line.isEmpty ? ' ' : line,
                    style: const pw.TextStyle(fontSize: 11),
                  ),
                ),
            ],
          ),
        ),
      );
    }

    if (lines.isEmpty) {
      doc.addPage(pw.Page(build: (_) => pw.SizedBox()));
    }
    return doc.save();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF0F172A),
        elevation: 0.5,
        title: Text(
          title,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
      ),
      body: MarkdownPreviewBody(markdown: markdown),
    );
  }
}
