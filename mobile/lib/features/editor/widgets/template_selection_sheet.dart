import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';

class DocumentTemplate {
  final String title;
  final String description;
  final IconData icon;
  final Color color;
  final String content;

  const DocumentTemplate({
    required this.title,
    required this.description,
    required this.icon,
    required this.color,
    required this.content,
  });
}

class TemplateSelectionSheet extends StatelessWidget {
  final void Function(DocumentTemplate template) onSelectTemplate;

  const TemplateSelectionSheet({super.key, required this.onSelectTemplate});

  static const List<DocumentTemplate> templates = [
    DocumentTemplate(
      title: 'Blank Document',
      description: 'Start fresh with a clean, unformatted A4 page.',
      icon: Icons.note_add_outlined,
      color: AppColors.primary,
      content: '',
    ),
    DocumentTemplate(
      title: 'Professional Resume / CV',
      description:
          'Structured layout for careers, education, and achievements.',
      icon: Icons.badge_outlined,
      color: AppColors.accentViolet,
      content: '''PROFESSIONAL RESUME

[YOUR NAME]
Software Engineer & Mobile Application Architect
Email: your.email@example.com | Phone: +1 (555) 019-2834 | Location: San Francisco, CA

PROFESSIONAL SUMMARY
Results-driven software engineer specializing in cross-platform mobile architecture, high-security document systems, and cloud infrastructure.

WORK EXPERIENCE
Senior Mobile Developer — Vertex Technologies (2023 - Present)
• Architected scalable document management applications using Flutter and TypeScript.
• Reduced client-side memory footprint by 35% through optimized widget lifecycles.
• Implemented end-to-end token rotation and encrypted local persistence.

Software Engineer — Global Systems Corp (2020 - 2023)
• Developed enterprise microservices and secure REST APIs.
• Integrated PostgreSQL database schemas with automated migration pipelines.

EDUCATION
B.S. in Computer Science — University of Technology (2016 - 2020)
• Honors: Magna Cum Laude

CORE SKILLS
• Languages: Dart, TypeScript, SQL, Python
• Frameworks: Flutter, Node.js, Express, Prisma
• Security: JWT, OAuth2, Cryptographic Hashing, Secure Storage''',
    ),
    DocumentTemplate(
      title: 'Business Project Proposal',
      description:
          'Executive summary, objectives, timeline, and budget estimation.',
      icon: Icons.business_center_outlined,
      color: Color(0xFF0D9488),
      content: '''PROJECT PROPOSAL: ENTERPRISE DOCUMENT ARCHITECTURE

1. EXECUTIVE SUMMARY
This proposal outlines the deployment of the Vertex Docs enterprise mobile ecosystem to centralize, secure, and streamline organizational document workflows.

2. PROJECT OBJECTIVES
• Centralize all PDF and Word documents into an encrypted PostgreSQL vault.
• Enable mobile staff to edit and annotate documents offline with instant cloud sync.
• Eliminate unauthorized file distribution through strict per-user ownership rules.

3. KEY DELIVERABLES
• Cross-platform Flutter Mobile Application for iOS and Android
• Hardened Node.js/Express backend with least-privilege database roles
• Integrated PDF generation and document conversion engine

4. TIMELINE & MILESTONES
• Phase 1: Authentication & Core Architecture (Weeks 1 - 2)
• Phase 2: Word-Style Document Editor & PDF Tools (Weeks 3 - 4)
• Phase 3: Enterprise Integration Testing & Deployment (Weeks 5 - 6)

5. ESTIMATED BUDGET
• Infrastructure & Database Provisioning: \$8,500
• Mobile Client Engineering: \$24,000
• Security Audit & Penetration Testing: \$6,500''',
    ),
    DocumentTemplate(
      title: 'Executive Meeting Minutes',
      description:
          'Record agenda items, discussion summaries, and action items.',
      icon: Icons.groups_outlined,
      color: Color(0xFF7C3AED),
      content: '''EXECUTIVE MEETING MINUTES

Meeting Topic: Vertex Docs Q4 Strategy & Roadmap
Date: October 30, 2026 | Time: 10:00 AM - 11:30 AM EST
Location: Conference Room A / Virtual
Facilitator: Executive Product Lead

ATTENDEES
• Alex Vance (Engineering Lead)
• Jordan Lee (Security Architect)
• Morgan Hayes (Product Designer)
• Casey Miller (Backend Engineer)

AGENDA
1. Review of Day 3 Authentication & Token Rotation
2. Word-Style Editor Feature Verification
3. Physical Device Testing on Android 16
4. Q1 Cloud Storage Deployment

DISCUSSION NOTES
• Authentication tests achieved 100% pass rate across all 11 test scenarios.
• Word-style mobile editor must support real-time PDF generation and undo/redo stacks.
• LAN IP configuration dialog approved to facilitate seamless physical phone testing.

ACTION ITEMS
[ ] Configure Android build settings for cleartext LAN testing — Assigned to: Alex
[ ] Finalize Word and PDF preview rendering widgets — Assigned to: Morgan
[ ] Prepare deployment migration scripts for production — Assigned to: Casey''',
    ),
    DocumentTemplate(
      title: 'Commercial Invoice Draft',
      description: 'Itemized billing table, payment terms, and client summary.',
      icon: Icons.receipt_long_outlined,
      color: Color(0xFFEA580C),
      content: '''COMMERCIAL INVOICE

INVOICE #: VTX-2026-1049
Date: October 30, 2026
Due Date: November 15, 2026

ISSUED BY:
Vertex Docs Technologies Inc.
742 Innovation Blvd, Suite 400
support@vertexdocs.com

BILLED TO:
Acme Enterprise Solutions
Attn: Accounts Payable
100 Corporate Way, New York, NY

ITEMIZED SERVICES:
1. Enterprise Mobile App Development (Flutter Frontend): \$12,500.00
2. Backend API & PostgreSQL 18 Architecture: \$8,000.00
3. Security Hardening & Penetration Verification: \$3,500.00
------------------------------------------------------------
SUBTOTAL: \$24,000.00
TAX (8.25%): \$1,980.00
TOTAL DUE: \$25,980.00

PAYMENT TERMS:
Net 15 days via Wire Transfer or Corporate ACH.
Bank: First Security Reserve
Account: 9482-1049-3820''',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      decoration: BoxDecoration(
        color: AppColors.surfaceColor(context),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.borderColor(context),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Choose a Document Template',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: AppColors.primaryColor(context),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Select a pre-formatted structure or start with a blank page',
            style: TextStyle(
              fontSize: 13,
              color: AppColors.textSecondaryColor(context),
            ),
          ),
          const SizedBox(height: 16),
          Flexible(
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: templates.length,
              separatorBuilder: (ctx, i) => const SizedBox(height: 10),
              itemBuilder: (ctx, i) {
                final t = templates[i];
                return InkWell(
                  onTap: () {
                    Navigator.of(context).pop();
                    onSelectTemplate(t);
                  },
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceCardColor(context),
                      border: Border.all(color: AppColors.borderColor(context)),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: t.color.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(t.icon, color: t.color, size: 24),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                t.title,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textColor(context),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                t.description,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: AppColors.textSecondaryColor(context),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Icon(
                          Icons.arrow_forward_ios_rounded,
                          size: 14,
                          color: AppColors.textMutedColor(context),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}
