import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../../core/constants/app_colors.dart';
import '../services/profile_api_service.dart';

class SupportCenterScreen extends StatefulWidget {
  final int initialTab;

  const SupportCenterScreen({super.key, this.initialTab = 0});

  static Future<void> show(BuildContext context, {int initialTab = 0}) {
    return Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SupportCenterScreen(initialTab: initialTab),
      ),
    );
  }

  @override
  State<SupportCenterScreen> createState() => _SupportCenterScreenState();
}

class _SupportCenterScreenState extends State<SupportCenterScreen> {
  final _formKey = GlobalKey<FormState>();
  final _subjectController = TextEditingController();
  final _messageController = TextEditingController();
  String _category = 'GENERAL';
  String _priority = 'MEDIUM';
  bool _submitting = false;
  bool _loadingTickets = false;
  List<SupportTicketItem> _tickets = const [];
  String _appVersionLabel = '1.0.6+8';

  @override
  void initState() {
    super.initState();
    _loadAppVersion();
    _loadTickets();
    if (widget.initialTab == 1 && _category == 'GENERAL') {
      _category = 'TECHNICAL';
    }
  }

  @override
  void dispose() {
    _subjectController.dispose();
    _messageController.dispose();
    super.dispose();
  }

  Future<void> _loadAppVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (mounted && info.version.isNotEmpty) {
        setState(
          () => _appVersionLabel = '${info.version}+${info.buildNumber}',
        );
      }
    } catch (_) {}
  }

  Future<void> _loadTickets() async {
    setState(() => _loadingTickets = true);
    try {
      final items = await ProfileApiService.getMySupportTickets();
      if (mounted) {
        setState(() {
          _tickets = items;
          _loadingTickets = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _loadingTickets = false);
      }
    }
  }

  Future<void> _submitTicket() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _submitting = true);
    try {
      await ProfileApiService.submitSupportTicket(
        subject: _subjectController.text.trim(),
        message: _messageController.text.trim(),
        category: _category,
        priority: _priority,
      );
      if (mounted) {
        _subjectController.clear();
        _messageController.clear();
        setState(() => _submitting = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Support request submitted. Our team will respond shortly.',
            ),
            backgroundColor: AppColors.success,
            behavior: SnackBarBehavior.floating,
          ),
        );
        await _loadTickets();
      }
    } catch (e) {
      if (mounted) {
        setState(() => _submitting = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.toString().replaceAll('Exception: ', '')),
            backgroundColor: AppColors.error,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      initialIndex: widget.initialTab.clamp(0, 2),
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          backgroundColor: AppColors.surface,
          foregroundColor: AppColors.text,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          title: const Text(
            'Support & About',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
          ),
          bottom: const TabBar(
            labelColor: AppColors.primary,
            unselectedLabelColor: AppColors.textSecondary,
            indicatorColor: AppColors.primary,
            tabs: [
              Tab(text: 'Help Center'),
              Tab(text: 'Contact / Report'),
              Tab(text: 'About'),
            ],
          ),
        ),
        body: TabBarView(
          children: [_buildHelpTab(), _buildReportTab(), _buildAboutTab()],
        ),
      ),
    );
  }

  Widget _buildHelpTab() {
    const faqs = [
      (
        q: 'How is Local Vault different from Cloud Vault?',
        a: 'Local Vault stores files offline in your encrypted device directory. Cloud Vault synchronizes documents across devices when your subscription includes cloud access.',
      ),
      (
        q: 'How do I edit Word (.docx) or PDF documents?',
        a: 'Tap any document from Home or Vault. PDFs open in the Full-Screen Viewer with an Edit PDF button; Word documents open in Reading Mode with an Edit switch.',
      ),
      (
        q: 'How does Electronic Signature Verification work?',
        a: 'From Request Signature, add signers, place fields, set an expiry, and send unique invitation links with optional OTP identity verification and audit trails.',
      ),
      (
        q: 'Will clearing cache delete my documents?',
        a: 'Never. Storage cleanup only removes temporary conversion and preview files. Your Local Vault and Cloud Vault documents remain untouched.',
      ),
    ];

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        ...faqs.map(
          (faq) => Card(
            margin: const EdgeInsets.only(bottom: 10),
            child: ExpansionTile(
              tilePadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 4,
              ),
              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              leading: Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: AppColors.primarySoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.help_outline_rounded,
                  color: AppColors.primary,
                  size: 18,
                ),
              ),
              title: Text(
                faq.q,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: AppColors.text,
                ),
              ),
              children: [
                Text(
                  faq.a,
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppColors.textSecondary,
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildReportTab() {
    return RefreshIndicator(
      onRefresh: _loadTickets,
      color: AppColors.primary,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border),
            ),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Contact Support or Report a Problem',
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.text,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Send a ticket directly to the JM Vertex Docs support team.',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: _category,
                          decoration: const InputDecoration(
                            labelText: 'Category',
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: 'GENERAL',
                              child: Text('General'),
                            ),
                            DropdownMenuItem(
                              value: 'TECHNICAL',
                              child: Text('Bug / Problem'),
                            ),
                            DropdownMenuItem(
                              value: 'ACCOUNT',
                              child: Text('Account'),
                            ),
                            DropdownMenuItem(
                              value: 'BILLING',
                              child: Text('Billing'),
                            ),
                            DropdownMenuItem(
                              value: 'DOCUMENT_TOOL',
                              child: Text('PDF / Word Tools'),
                            ),
                            DropdownMenuItem(
                              value: 'AI_ASSISTANT',
                              child: Text('Vertex AI'),
                            ),
                          ],
                          onChanged: _submitting
                              ? null
                              : (v) {
                                  if (v != null) setState(() => _category = v);
                                },
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: _priority,
                          decoration: const InputDecoration(
                            labelText: 'Priority',
                          ),
                          items: const [
                            DropdownMenuItem(value: 'LOW', child: Text('Low')),
                            DropdownMenuItem(
                              value: 'MEDIUM',
                              child: Text('Medium'),
                            ),
                            DropdownMenuItem(
                              value: 'HIGH',
                              child: Text('High'),
                            ),
                            DropdownMenuItem(
                              value: 'URGENT',
                              child: Text('Urgent'),
                            ),
                          ],
                          onChanged: _submitting
                              ? null
                              : (v) {
                                  if (v != null) setState(() => _priority = v);
                                },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _subjectController,
                    enabled: !_submitting,
                    decoration: const InputDecoration(
                      labelText: 'Subject',
                      hintText: 'Briefly describe the issue or question',
                    ),
                    validator: (val) {
                      final trimmed = val?.trim() ?? '';
                      if (trimmed.length < 3) {
                        return 'Enter a subject (at least 3 characters)';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _messageController,
                    enabled: !_submitting,
                    minLines: 4,
                    maxLines: 6,
                    decoration: const InputDecoration(
                      labelText: 'Details',
                      hintText:
                          'Include steps, document type, or error details...',
                      alignLabelWithHint: true,
                    ),
                    validator: (val) {
                      final trimmed = val?.trim() ?? '';
                      if (trimmed.length < 5) {
                        return 'Please enter at least 5 characters';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 14),
                  ElevatedButton.icon(
                    onPressed: _submitting ? null : _submitTicket,
                    icon: _submitting
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.send_rounded, size: 18),
                    label: Text(_submitting ? 'Sending...' : 'Submit Ticket'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          const Text(
            'Your Recent Tickets',
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
              color: AppColors.text,
            ),
          ),
          const SizedBox(height: 8),
          if (_loadingTickets)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(
                child: CircularProgressIndicator(color: AppColors.primary),
              ),
            )
          else if (_tickets.isEmpty)
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.border),
              ),
              child: const Text(
                'No support tickets yet.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
              ),
            )
          else
            ..._tickets.map((t) {
              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            t.subject,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                              color: AppColors.text,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.primarySoft,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            t.status,
                            style: const TextStyle(
                              color: AppColors.primary,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${t.category} • Updated ${DateFormat('MMM d, h:mm a').format(t.updatedAt.toLocal())}',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _buildAboutTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            children: [
              Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  color: AppColors.primarySoft,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Icon(
                  Icons.description_rounded,
                  color: AppColors.primary,
                  size: 32,
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'JM Vertex Docs',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: AppColors.text,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Version $_appVersionLabel',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(height: 10),
              const Text(
                'Document creation, PDF tooling, electronic signatures, encrypted Local Vault, and Cloud synchronization in one Light-first workspace.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  color: AppColors.textSecondary,
                  height: 1.45,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Container(
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            children: [
              ListTile(
                leading: const Icon(
                  Icons.privacy_tip_outlined,
                  color: AppColors.primary,
                ),
                title: const Text('Privacy Policy'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => Navigator.of(context).pushNamed('/legal/privacy'),
              ),
              const Divider(height: 1, indent: 56),
              ListTile(
                leading: const Icon(
                  Icons.gavel_rounded,
                  color: AppColors.primary,
                ),
                title: const Text('Terms and Conditions'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => Navigator.of(context).pushNamed('/legal/terms'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
