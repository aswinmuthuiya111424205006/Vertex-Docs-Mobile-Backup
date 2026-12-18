import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/legal_config.dart';
import '../widgets/draft_legal_banner.dart';

class PrivacyPolicyScreen extends StatelessWidget {
  const PrivacyPolicyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text(
          'Privacy Notice',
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
                      ? 'Version ${LegalConfig.privacyPolicyVersion}'
                      : 'Version ${LegalConfig.privacyPolicyVersion} (DRAFT AUDIT COPY)',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primaryDark,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              _buildSection(
                '1. Overview & Data Protection Principles',
                'JM Doxs values your privacy and practices data minimization. '
                    'We believe your documents belong to you. Our architecture is designed to perform '
                    'core document manipulations locally on your device whenever possible.',
              ),
              _buildSection(
                '2. Information We Collect',
                '• Account Identification: Email address, encrypted password hash, and optional display name.\n'
                    '• Document Data: Files stored in your Local Vault remain strictly on your physical device. '
                    'Files stored in the Cloud Vault are encrypted and stored in cloud object storage solely to enable cross-device synchronization.\n'
                    '• Transaction Data: When purchasing a subscription, payments are processed by our payment gateway (Razorpay). '
                    'We store transaction identifiers, amounts, and dates to satisfy mandatory statutory tax and accounting obligations.\n'
                    '• Consent Records: We record timestamps and policy versions for Terms acceptance, Privacy Notice acknowledgement, '
                    'and optional Cloud AI or marketing consents.',
              ),
              _buildSection(
                '3. Third-Party Data Disclosures & Cloud AI',
                '• AI Document Processing: We do NOT send your documents to external AI services unless you explicitly grant '
                    'Cloud AI Processing Consent. When enabled, selected document text is transmitted securely to Google Gemini or OpenAI '
                    'solely to fulfill your specific AI requests (e.g., summarization, translation, Q&A).\n'
                    '• Payment Processing: Payment details are securely handled by Razorpay. We do not store raw credit card numbers or CVVs.\n'
                    '• Cloud Infrastructure: Encrypted cloud documents and backups are hosted on enterprise cloud servers (AWS / S3-compatible).',
              ),
              _buildSection(
                '4. Legal Bases for Processing',
                '• Contractual Necessity: Providing account authentication, cloud document sync, and PDF processing services.\n'
                    '• Statutory Obligation: Retaining anonymized financial records as required by taxation and corporate statutes.\n'
                    '• Explicit Consent: Cloud AI document analysis and promotional marketing communications.',
              ),
              _buildSection(
                '5. Data Retention & Account Deletion',
                'When you delete your account:\n'
                    '• Your user profile and authentication credentials are permanently deleted.\n'
                    '• All cloud documents and associated cloud storage objects are irrevocably purged.\n'
                    '• Statutory financial records are preserved for the mandatory legal period but are fully stripped of personal identifiers.',
              ),
              _buildSection(
                '6. Your Rights & Consent Withdrawal',
                'You have the right to:\n'
                    '• Access and export your personal account data.\n'
                    '• Withdraw Cloud AI processing consent at any time via Settings.\n'
                    '• Request immediate and permanent erasure of your account and cloud documents.\n'
                    '• Contact our privacy team at privacy@vertexdocs.app for any inquiries or requests.',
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
