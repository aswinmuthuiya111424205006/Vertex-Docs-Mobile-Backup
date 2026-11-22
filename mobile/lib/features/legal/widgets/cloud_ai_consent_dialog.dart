import 'package:flutter/material.dart';
import '../../../core/constants/app_colors.dart';

class CloudAiConsentDialog extends StatelessWidget {
  final String? documentTitle;

  const CloudAiConsentDialog({
    super.key,
    this.documentTitle,
  });

  static Future<bool> show(
    BuildContext context, {
    String? documentTitle,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => CloudAiConsentDialog(documentTitle: documentTitle),
    );
    return result ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
      titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 12),
      contentPadding: const EdgeInsets.symmetric(horizontal: 24),
      actionsPadding: const EdgeInsets.fromLTRB(24, 16, 24, 20),
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.cloud_sync_rounded,
              color: AppColors.primary,
              size: 24,
            ),
          ),
          const SizedBox(width: 14),
          const Expanded(
            child: Text(
              'Cloud AI Consent',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: AppColors.primary,
              ),
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              documentTitle != null && documentTitle!.isNotEmpty
                  ? 'To analyze "$documentTitle" and answer your queries, relevant excerpts of this document will be processed by Cloud AI.'
                  : 'To enable AI document chat, summarization, and translation, relevant document excerpts and queries will be processed by Cloud AI.',
              style: TextStyle(
                fontSize: 13,
                height: 1.45,
                color: isDark ? const Color(0xFFCBD5E1) : AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: isDark
                    ? const Color(0xFF0F172A)
                    : AppColors.royalBlueSoft.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isDark
                      ? const Color(0xFF334155)
                      : AppColors.borderSubtle,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildDisclosureItem(
                    icon: Icons.hub_rounded,
                    title: 'Providers',
                    description:
                        'Processed via Google Gemini API & OpenAI API services.',
                    isDark: isDark,
                  ),
                  const SizedBox(height: 10),
                  _buildDisclosureItem(
                    icon: Icons.shield_outlined,
                    title: 'Data Usage',
                    description:
                        'Handled according to applicable provider API data usage terms. We do not train models on your private documents.',
                    isDark: isDark,
                  ),
                  const SizedBox(height: 10),
                  _buildDisclosureItem(
                    icon: Icons.lock_outline_rounded,
                    title: 'Transport Security',
                    description:
                        'Encrypted in transit using standard HTTPS/TLS and processed ephemerally to fulfill your request.',
                    isDark: isDark,
                  ),
                  const SizedBox(height: 10),
                  _buildDisclosureItem(
                    icon: Icons.dns_rounded,
                    title: 'Self-Hosted AI',
                    description:
                        'When self-hosted models (Ollama) are active on JM Doxs backend servers, processing occurs internally without third-party transmission.',
                    isDark: isDark,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'You can withdraw this consent at any time in Account Settings. Withdrawing immediately halts all future cloud AI processing.',
              style: TextStyle(
                fontSize: 11,
                fontStyle: FontStyle.italic,
                color: isDark ? const Color(0xFF94A3B8) : AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(
            'Cancel',
            style: TextStyle(
              color: isDark ? const Color(0xFF94A3B8) : AppColors.textMuted,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        ElevatedButton(
          onPressed: () => Navigator.of(context).pop(true),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primary,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          ),
          child: const Text(
            'Enable Cloud AI',
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildDisclosureItem({
    required IconData icon,
    required String title,
    required String description,
    required bool isDark,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          icon,
          size: 16,
          color: AppColors.primary,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: RichText(
            text: TextSpan(
              style: TextStyle(
                fontSize: 11.5,
                height: 1.35,
                color: isDark ? const Color(0xFFE2E8F0) : AppColors.textPrimary,
              ),
              children: [
                TextSpan(
                  text: '$title: ',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                TextSpan(text: description),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
