import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/legal_config.dart';
import '../widgets/draft_legal_banner.dart';

class TermsOfServiceScreen extends StatelessWidget {
  const TermsOfServiceScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text(
          'Terms of Service',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: AppColors.text,
          ),
        ),
        backgroundColor: AppColors.surface,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back_ios_new_rounded,
            color: AppColors.text,
            size: 20,
          ),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const DraftLegalBanner(),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: AppColors.primarySoft,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  LegalConfig.LEGAL_DOCUMENTS_APPROVED
                      ? 'Version ${LegalConfig.termsVersion}'
                      : 'Version ${LegalConfig.termsVersion} (DRAFT AUDIT COPY)',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primaryDark,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              _buildSection(
                '1. Acceptance of Terms',
                'By registering for, accessing, or using JM Doxs (Vertex Docs Mobile), '
                    'you acknowledge that you have read and agree to be bound by these Terms of Service. '
                    'If you do not agree to these terms, you must not use or access the application.',
              ),
              _buildSection(
                '2. Description of Service',
                'JM Doxs provides document productivity software encompassing:\n'
                    '• Local Vault: On-device encrypted document management and offline viewing.\n'
                    '• PDF Utility Tools: Conversion, merging, splitting, watermarking, and editing executed primarily on your client device.\n'
                    '• Optional Cloud Vault & Sync: Remote cloud storage and multi-device access for authenticated subscribers.\n'
                    '• Optional Cloud AI Analysis: Cloud-based document analysis powered by external LLM providers (e.g., Google Gemini and OpenAI).',
              ),
              _buildSection(
                '3. User Responsibilities & Account Security',
                'You are responsible for maintaining the confidentiality of your account credentials, '
                    'passwords, and biometric authentication mechanisms. You agree to notify JM Doxs immediately '
                    'of any unauthorized access or breach of security.',
              ),
              _buildSection(
                '4. Subscriptions, Payments & Cancellations',
                'Certain features, including extended Cloud Vault storage and advanced AI integrations, '
                    'require an active paid subscription. Payments are processed via authorized third-party gateways '
                    '(e.g., Razorpay). By subscribing, you agree to recurring billing terms until cancellation.',
              ),
              _buildSection(
                '5. Cloud AI Processing Consent',
                'Cloud AI features require explicit, separate opt-in consent before document text or metadata '
                    'is transmitted to third-party AI providers. Users may withdraw Cloud AI consent at any time '
                    'within account settings without terminating their account.',
              ),
              _buildSection(
                '6. Intellectual Property & Document Ownership',
                'You retain full and complete ownership of all documents, text, images, and files you create, '
                    'import, or process with JM Doxs. JM Doxs does not claim any copyright or proprietary interest '
                    'in your user content.',
              ),
              _buildSection(
                '7. Limitation of Liability',
                'To the maximum extent permitted by applicable law, JM Doxs is provided "as is" and "as available", '
                    'without warranties of any kind, whether express or implied. JM Doxs shall not be liable for any '
                    'indirect, incidental, or consequential damages resulting from the use or inability to use the service.',
              ),
              _buildSection(
                '8. Termination',
                'You may delete your account at any time through the in-app account deletion workflow. '
                    'Upon deletion, all user profile data and cloud storage documents will be permanently purged in '
                    'accordance with our Privacy Policy.',
              ),
              _buildSection(
                '9. Contact & Governance',
                LegalConfig.LEGAL_DOCUMENTS_APPROVED
                    ? 'For inquiries regarding these terms, please contact legal@vertexdocs.app.'
                    : 'For inquiries regarding these terms, please contact legal@vertexdocs.app. '
                          'These terms are subject to formal revision and legal counsel approval prior to production release.',
              ),
              const SizedBox(height: 32),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSection(String title, String content) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 20.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: AppColors.text,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            content,
            style: const TextStyle(
              fontSize: 14,
              color: AppColors.textSecondary,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }
}
