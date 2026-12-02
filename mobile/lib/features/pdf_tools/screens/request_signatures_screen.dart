import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import '../../../core/config/api_config.dart';
import '../../../core/constants/app_colors.dart';
import '../models/signature_request_models.dart';
import '../services/signature_request_service.dart';
import '../widgets/document_picker_hero_card.dart';
import '../widgets/local_vault_pdf_picker_modal.dart';
import '../widgets/pdf_source_selection_sheet.dart';
import '../widgets/tool_app_bar.dart';
import 'recipient_signing_screen.dart';

class RequestSignaturesScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const RequestSignaturesScreen({
    super.key,
    this.initialFile,
    this.initialFileName,
  });

  @override
  State<RequestSignaturesScreen> createState() =>
      _RequestSignaturesScreenState();
}

class _RequestSignaturesScreenState extends State<RequestSignaturesScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const Duration _pollingInterval = Duration(seconds: 12);

  late TabController _tabController;
  Timer? _pollingTimer;

  // Wizard state
  File? _selectedFile;
  Uint8List? _fileBytes;
  String? _fileName;
  int _pageCount = 1;
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _messageController = TextEditingController();

  SigningOrder _signingOrder = SigningOrder.parallel;
  int _expiresInDays = 14;

  final List<SignatureRecipientItem> _recipients = [];
  final List<SignatureFieldItem> _fields = [];

  // Temporary recipient controllers
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();

  bool _isSubmitting = false;

  String _getSigningUrl(String? tokenHash) {
    if (tokenHash == null || tokenHash.isEmpty) return '';
    return '${ApiConfig.baseUrl}/signature-requests/sign/$tokenHash';
  }

  // Track dashboard state
  List<SignatureRequestItem> _trackRequests = [];
  bool _isLoadingDashboard = false;
  String? _dashboardError;
  DateTime? _lastSyncedAt;
  String _statusFilter = 'ALL';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _tabController = TabController(length: 2, vsync: this);
    _tabController.addListener(_handleTabChange);

    if (widget.initialFile != null) {
      _loadFile(widget.initialFile!, widget.initialFileName ?? 'document.pdf');
    }
  }

  void _handleTabChange() {
    if (_tabController.indexIsChanging) return;
    if (_tabController.index == 1) {
      _loadDashboardRequests();
      _startPolling();
    } else {
      _stopPolling();
    }
  }

  void _startPolling() {
    _pollingTimer?.cancel();
    _pollingTimer = Timer.periodic(_pollingInterval, (_) {
      if (mounted && _tabController.index == 1 && !_isLoadingDashboard) {
        _loadDashboardRequests(silent: true);
      }
    });
  }

  void _stopPolling() {
    _pollingTimer?.cancel();
    _pollingTimer = null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (_tabController.index == 1) {
        _loadDashboardRequests(silent: true);
        _startPolling();
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      _stopPolling();
    }
  }

  @override
  void dispose() {
    _stopPolling();
    WidgetsBinding.instance.removeObserver(this);
    _tabController.removeListener(_handleTabChange);
    _tabController.dispose();
    _titleController.dispose();
    _messageController.dispose();
    _nameController.dispose();
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _loadFile(File file, String name) async {
    try {
      final bytes = await file.readAsBytes();
      final doc = sf.PdfDocument(inputBytes: bytes);
      final count = doc.pages.count;
      doc.dispose();

      setState(() {
        _selectedFile = file;
        _fileBytes = bytes;
        _fileName = name;
        _pageCount = count;
        if (_titleController.text.isEmpty) {
          _titleController.text = name
              .replaceAll('.pdf', '')
              .replaceAll('_', ' ');
        }
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Failed to read PDF: $e')));
    }
  }

  Future<void> _pickPdfSource() async {
    final choice = await PdfSourceSelectionSheet.show(context);
    if (choice == null || !mounted) return;

    if (choice == PdfSourceChoice.localVault) {
      final docs = await LocalVaultPdfPickerModal.show(context);
      if (docs != null && docs.isNotEmpty && docs.first.storagePath != null) {
        final file = File(docs.first.storagePath!);
        if (await file.exists()) {
          await _loadFile(file, docs.first.fileName);
        }
      }
    } else if (choice == PdfSourceChoice.deviceStorage) {
      final pickedFiles = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
      );
      if (pickedFiles.isNotEmpty) {
        final picked = pickedFiles.first;
        if (picked.path != null && picked.path!.isNotEmpty) {
          final candidate = File(picked.path!);
          if (await candidate.exists()) {
            await _loadFile(candidate, picked.name);
            return;
          }
        }
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Could not read the selected PDF file from storage.',
              ),
            ),
          );
        }
      }
    }
  }

  void _addRecipient() {
    final name = _nameController.text.trim();
    final email = _emailController.text.trim();

    if (name.isEmpty || email.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please provide both recipient name and email.'),
        ),
      );
      return;
    }

    final emailRegex = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');
    if (!emailRegex.hasMatch(email)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please provide a valid email address.')),
      );
      return;
    }

    final isDuplicate = _recipients.any(
      (r) => r.email.trim().toLowerCase() == email.toLowerCase(),
    );
    if (isDuplicate) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Recipient $email is already added.')),
      );
      return;
    }

    setState(() {
      final newRecipient = SignatureRecipientItem(
        id: 'rec_${DateTime.now().millisecondsSinceEpoch}',
        name: name,
        email: email,
        orderIndex: _recipients.length,
      );
      _recipients.add(newRecipient);

      // Automatically add default signature and date fields for this recipient
      _fields.add(
        SignatureFieldItem(
          id: 'field_sig_${DateTime.now().millisecondsSinceEpoch}',
          recipientId: newRecipient.id,
          recipientEmail: newRecipient.email,
          fieldType: SignatureFieldType.signature,
          pageIndex: 0,
          normalizedX: 0.1,
          normalizedY: 0.75,
          normalizedWidth: 0.35,
          normalizedHeight: 0.1,
        ),
      );
      _fields.add(
        SignatureFieldItem(
          id: 'field_date_${DateTime.now().millisecondsSinceEpoch}',
          recipientId: newRecipient.id,
          recipientEmail: newRecipient.email,
          fieldType: SignatureFieldType.date,
          pageIndex: 0,
          normalizedX: 0.55,
          normalizedY: 0.75,
          normalizedWidth: 0.35,
          normalizedHeight: 0.08,
        ),
      );

      _nameController.clear();
      _emailController.clear();
    });
  }

  void _removeRecipient(int index) {
    setState(() {
      final removed = _recipients.removeAt(index);
      _fields.removeWhere(
        (f) => f.recipientEmail == removed.email || f.recipientId == removed.id,
      );
    });
  }

  Future<void> _submitRequest() async {
    if (_isSubmitting) return;

    if (_fileBytes == null || _fileName == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select a PDF document first.')),
      );
      return;
    }

    if (_recipients.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please add at least one recipient.')),
      );
      return;
    }

    setState(() => _isSubmitting = true);

    try {
      final request = await SignatureRequestService.createRequest(
        fileBytes: _fileBytes!,
        fileName: _fileName!,
        title: _titleController.text.trim().isNotEmpty
            ? _titleController.text.trim()
            : _fileName!,
        message: _messageController.text.trim(),
        signingOrder: _signingOrder,
        expiresInDays: _expiresInDays,
        recipients: _recipients,
        fields: _fields,
      );

      if (mounted) {
        setState(() => _isSubmitting = false);
        final summary = request.emailSummary;
        final allAccepted =
            summary != null && summary.accepted > 0 && summary.failed == 0;
        final someAccepted =
            summary != null && summary.accepted > 0 && summary.failed > 0;
        final summaryBannerColor = allAccepted
            ? const Color(0xFFDCFCE7)
            : (someAccepted
                  ? const Color(0xFFFEF3C7)
                  : const Color(0xFFFEE2E2));
        final summaryTextColor = allAccepted
            ? const Color(0xFF166534)
            : (someAccepted
                  ? const Color(0xFF92400E)
                  : const Color(0xFF991B1B));
        final summaryMessage = allAccepted
            ? 'Accepted by SMTP for ${summary.accepted} recipient(s).'
            : someAccepted
            ? 'SMTP accepted ${summary.accepted}, failed ${summary.failed}. Share direct links for failed recipients.'
            : (summary != null && !summary.smtpConfigured)
            ? 'Email not sent: SMTP is not configured on the server. Share the direct signing links below.'
            : 'Email not sent: SMTP delivery failed or was rejected. Share the direct signing links below.';

        await showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            title: const Row(
              children: [
                Icon(Icons.mark_email_read, color: Color(0xFF4F46E5), size: 28),
                SizedBox(width: 10),
                Text('Invitation Created'),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Signature request for "${request.title}" has been saved with ${request.recipients.length} recipient(s).',
                    style: TextStyle(
                      fontSize: 13,
                      color: AppColors.textSecondaryColor(context),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: summaryBannerColor,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      summaryMessage,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: summaryTextColor,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Divider(),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Icon(
                        Icons.link_rounded,
                        color: AppColors.primaryColor(context),
                        size: 18,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Direct Signing Links (Copy & Share)',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                          color: AppColors.textColor(context),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  for (final rec in request.recipients) ...[
                    Builder(
                      builder: (_) {
                        EmailDeliveryItem? delivery;
                        for (final d in request.emailDelivery) {
                          if (d.email.toLowerCase() ==
                              rec.email.toLowerCase()) {
                            delivery = d;
                            break;
                          }
                        }
                        final link =
                            (delivery?.signingUrl != null &&
                                delivery!.signingUrl!.isNotEmpty)
                            ? delivery.signingUrl!
                            : _getSigningUrl(rec.tokenHash);
                        final emailDelivered = delivery?.delivered ?? false;
                        final statusLabel = delivery == null
                            ? 'Pending'
                            : (emailDelivered
                                  ? 'Accepted by SMTP'
                                  : 'Email not sent${delivery.reason != null && delivery.reason!.isNotEmpty ? ': ${delivery.reason}' : ''}');

                        return Container(
                          margin: const EdgeInsets.symmetric(vertical: 4),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceCardColor(context),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: AppColors.borderColor(context),
                            ),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      rec.name,
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 12,
                                        color: AppColors.textColor(context),
                                      ),
                                    ),
                                    Text(
                                      rec.email,
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: AppColors.textSecondaryColor(
                                          context,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      statusLabel,
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w600,
                                        color: emailDelivered
                                            ? const Color(0xFF166534)
                                            : const Color(0xFFB45309),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                icon: const Icon(
                                  Icons.copy_rounded,
                                  size: 18,
                                  color: Color(0xFF4F46E5),
                                ),
                                tooltip: 'Copy Signing Link',
                                onPressed: () {
                                  Clipboard.setData(ClipboardData(text: link));
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        'Signing link for ${rec.name} copied.',
                                      ),
                                    ),
                                  );
                                },
                              ),
                              IconButton(
                                icon: const Icon(
                                  Icons.share_rounded,
                                  size: 18,
                                  color: Color(0xFF4F46E5),
                                ),
                                tooltip: 'Share Invitation Link',
                                onPressed: () {
                                  SharePlus.instance.share(
                                    ShareParams(
                                      text:
                                          'Please review and sign "${request.title}": $link',
                                      subject:
                                          'Signature Request: ${request.title}',
                                    ),
                                  );
                                },
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () {
                  Navigator.of(ctx).pop();
                  _tabController.animateTo(1);
                },
                child: const Text('View Dashboard'),
              ),
              ElevatedButton(
                onPressed: () {
                  Navigator.of(ctx).pop();
                  setState(() {
                    _recipients.clear();
                    _fields.clear();
                    _messageController.clear();
                  });
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                child: const Text(
                  'New Request',
                  style: TextStyle(color: Colors.white),
                ),
              ),
            ],
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSubmitting = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to send signature request: $e')),
        );
      }
    }
  }

  Future<void> _loadDashboardRequests({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _isLoadingDashboard = true;
        _dashboardError = null;
      });
    }
    try {
      final list = await SignatureRequestService.listRequests(
        statusFilter: _statusFilter,
      );
      if (!mounted) return;
      setState(() {
        _trackRequests = list;
        _isLoadingDashboard = false;
        _dashboardError = null;
        _lastSyncedAt = DateTime.now();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoadingDashboard = false;
        _dashboardError = e.toString();
      });
    }
  }

  void _showRequestDetailsSheet(SignatureRequestItem req) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.75,
          maxChildSize: 0.95,
          minChildSize: 0.5,
          builder: (_, scrollController) {
            return Container(
              padding: const EdgeInsets.all(20),
              child: ListView(
                controller: scrollController,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          req.title,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: _getStatusColor(req.status)
                              .withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          req.status.displayName,
                          style: TextStyle(
                            color: _getStatusColor(req.status),
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Order: ${req.signingOrder == SigningOrder.parallel ? "Parallel" : "Sequential"} • Created: ${req.createdAt.toLocal().toString().split(' ').first}',
                    style: const TextStyle(
                      color: Color(0xFF64748B),
                      fontSize: 13,
                    ),
                  ),
                  const Divider(height: 24),

                  // Recipients
                  const Text(
                    'Recipients & Signatures',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                  const SizedBox(height: 10),
                  ...req.recipients.map((r) {
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.secondaryCardColor(context),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: AppColors.borderColor(context),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            r.status == RecipientStatus.signed
                                ? Icons.check_circle
                                : r.status == RecipientStatus.viewed
                                ? Icons.visibility
                                : Icons.schedule,
                            color: r.status == RecipientStatus.signed
                                ? const Color(0xFF10B981)
                                : r.status == RecipientStatus.viewed
                                ? const Color(0xFF3B82F6)
                                : const Color(0xFF94A3B8),
                            size: 20,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  r.name,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 14,
                                  ),
                                ),
                                Text(
                                  r.email,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Color(0xFF64748B),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (r.tokenHash != null &&
                              req.status != RequestStatus.cancelled) ...[
                            IconButton(
                              icon: const Icon(
                                Icons.copy_rounded,
                                size: 18,
                                color: Color(0xFF4F46E5),
                              ),
                              tooltip: 'Copy Signing Link',
                              onPressed: () {
                                final link = _getSigningUrl(r.tokenHash);
                                Clipboard.setData(ClipboardData(text: link));
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      'Signing link for ${r.name} copied.',
                                    ),
                                  ),
                                );
                              },
                            ),
                            IconButton(
                              icon: const Icon(
                                Icons.share_rounded,
                                size: 18,
                                color: Color(0xFF4F46E5),
                              ),
                              tooltip: 'Share Invitation Link',
                              onPressed: () {
                                final link = _getSigningUrl(r.tokenHash);
                                SharePlus.instance.share(
                                  ShareParams(
                                    text:
                                        'Please review and sign "${req.title}": $link',
                                    subject: 'Signature Request: ${req.title}',
                                  ),
                                );
                              },
                            ),
                            TextButton(
                              onPressed: () {
                                Navigator.of(ctx).pop();
                                Navigator.of(context)
                                    .push(
                                      MaterialPageRoute(
                                        builder: (_) => RecipientSigningScreen(
                                          tokenHash: r.tokenHash!,
                                          initialDocumentTitle: req.title,
                                        ),
                                      ),
                                    )
                                    .then((_) => _loadDashboardRequests());
                              },
                              child: const Text(
                                'Sign Link',
                                style: TextStyle(fontSize: 12),
                              ),
                            ),
                          ],
                        ],
                      ),
                    );
                  }),

                  const SizedBox(height: 14),

                  // Audit Trail Timeline
                  const Text(
                    'Verified Audit Trail',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                  const SizedBox(height: 10),
                  if (req.auditLogs.isEmpty)
                    const Text(
                      'No audit events logged.',
                      style: TextStyle(color: Color(0xFF94A3B8), fontSize: 13),
                    )
                  else
                    ...req.auditLogs.map((log) {
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(
                              Icons.circle,
                              size: 8,
                              color: Color(0xFF6366F1),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        log.action,
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 12,
                                          color: AppColors.textColor(context),
                                        ),
                                      ),
                                      Text(
                                        log.timestamp
                                            .toLocal()
                                            .toString()
                                            .split('.')
                                            .first,
                                        style: TextStyle(
                                          fontSize: 10,
                                          color: AppColors.textSecondaryColor(
                                            context,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  Text(
                                    log.details ?? log.actorEmail,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: AppColors.textSecondaryColor(
                                        context,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    }),

                  const SizedBox(height: 20),

                  // Actions
                  Row(
                    children: [
                      if (req.status != RequestStatus.completed &&
                          req.status != RequestStatus.cancelled) ...[
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              await SignatureRequestService.sendReminder(
                                req.id,
                              );
                              if (!mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Reminders sent to pending recipients.',
                                  ),
                                ),
                              );
                              if (ctx.mounted) Navigator.of(ctx).pop();
                              _loadDashboardRequests();
                            },
                            icon: const Icon(Icons.alarm, size: 16),
                            label: const Text('Send Reminder'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              await SignatureRequestService.cancelRequest(
                                req.id,
                              );
                              if (!mounted) return;
                              if (ctx.mounted) Navigator.of(ctx).pop();
                              _loadDashboardRequests();
                            },
                            style: OutlinedButton.styleFrom(
                              foregroundColor: const Color(0xFFEF4444),
                            ),
                            icon: const Icon(Icons.cancel, size: 16),
                            label: const Text('Cancel'),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Color _getStatusColor(RequestStatus status) {
    switch (status) {
      case RequestStatus.completed:
        return const Color(0xFF10B981);
      case RequestStatus.partiallySigned:
      case RequestStatus.viewed:
        return const Color(0xFF3B82F6);
      case RequestStatus.sent:
        return const Color(0xFF6366F1);
      case RequestStatus.declined:
      case RequestStatus.cancelled:
        return const Color(0xFFEF4444);
      case RequestStatus.expired:
        return const Color(0xFFF59E0B);
      case RequestStatus.draft:
        return const Color(0xFF64748B);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: const ToolAppBar(
        title: 'Request Signatures',
        subtitle: 'Digital Signature Invitations & Tracking',
      ),
      body: Column(
        children: [
          Container(
            color: AppColors.surfaceColor(context),
            child: TabBar(
              controller: _tabController,
              labelColor: AppColors.primaryColor(context),
              unselectedLabelColor: AppColors.textSecondaryColor(context),
              indicatorColor: AppColors.primaryColor(context),
              indicatorWeight: 3,
              tabs: const [
                Tab(icon: Icon(Icons.edit_document), text: 'New Request'),
                Tab(icon: Icon(Icons.assignment), text: 'Track Requests'),
              ],
            ),
          ),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [_buildNewRequestTab(), _buildTrackRequestsTab()],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNewRequestTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Step 1: Document Picker
          DocumentPickerHeroCard(
            title: _fileName ?? 'Select PDF Document',
            subtitle: _selectedFile != null
                ? '$_pageCount page(s) ready for recipient signing'
                : 'Choose from device storage or cloud vault',
            icon: Icons.picture_as_pdf,
            onSelectPressed: _pickPdfSource,
          ),
          const SizedBox(height: 18),

          // Request Title
          TextField(
            controller: _titleController,
            style: TextStyle(color: AppColors.textColor(context)),
            decoration: InputDecoration(
              labelText: 'Document Title',
              hintText: 'e.g. Consulting Agreement 2026',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              filled: true,
              fillColor: AppColors.inputFillColor(context),
            ),
          ),
          const SizedBox(height: 14),

          // Step 2: Signing Order
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.surfaceCardColor(context),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.borderColor(context)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Signing Order',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    color: AppColors.textColor(context),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        onTap: () => setState(
                          () => _signingOrder = SigningOrder.parallel,
                        ),
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            vertical: 10,
                            horizontal: 12,
                          ),
                          decoration: BoxDecoration(
                            color: _signingOrder == SigningOrder.parallel
                                ? AppColors.primaryColor(context)
                                      .withValues(alpha: 0.14)
                                : AppColors.inputFillColor(context),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: _signingOrder == SigningOrder.parallel
                                  ? AppColors.primaryColor(context)
                                  : AppColors.borderColor(context),
                            ),
                          ),
                          child: Center(
                            child: Text(
                              'Parallel (All at once)',
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 13,
                                color: _signingOrder == SigningOrder.parallel
                                    ? AppColors.primaryColor(context)
                                    : AppColors.textSecondaryColor(context),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: InkWell(
                        onTap: () => setState(
                          () => _signingOrder = SigningOrder.sequential,
                        ),
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            vertical: 10,
                            horizontal: 12,
                          ),
                          decoration: BoxDecoration(
                            color: _signingOrder == SigningOrder.sequential
                                ? AppColors.primaryColor(context)
                                      .withValues(alpha: 0.14)
                                : AppColors.inputFillColor(context),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: _signingOrder == SigningOrder.sequential
                                  ? AppColors.primaryColor(context)
                                  : AppColors.borderColor(context),
                            ),
                          ),
                          child: Center(
                            child: Text(
                              'Sequential (In order)',
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 13,
                                color: _signingOrder == SigningOrder.sequential
                                    ? AppColors.primaryColor(context)
                                    : AppColors.textSecondaryColor(context),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),

          // Step 3: Add Recipients
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.surfaceCardColor(context),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.borderColor(context)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Add Recipients',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      flex: 4,
                      child: TextField(
                        controller: _nameController,
                        decoration: InputDecoration(
                          hintText: 'Recipient Name',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 10,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 5,
                      child: TextField(
                        controller: _emailController,
                        keyboardType: TextInputType.emailAddress,
                        decoration: InputDecoration(
                          hintText: 'Email Address',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 10,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      onPressed: _addRecipient,
                      icon: const Icon(
                        Icons.add_circle,
                        color: AppColors.primary,
                        size: 30,
                      ),
                    ),
                  ],
                ),
                if (_recipients.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  const Divider(),
                  ..._recipients.asMap().entries.map((entry) {
                    final idx = entry.key;
                    final r = entry.value;
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 12,
                            backgroundColor: AppColors.primary.withValues(
                              alpha: 0.1,
                            ),
                            child: Text(
                              '${idx + 1}',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: AppColors.primary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${r.name} (${r.email})',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          IconButton(
                            icon: const Icon(
                              Icons.remove_circle_outline,
                              color: Colors.red,
                              size: 18,
                            ),
                            onPressed: () => _removeRecipient(idx),
                          ),
                        ],
                      ),
                    );
                  }),
                ],
              ],
            ),
          ),
          const SizedBox(height: 18),

          // Message & Expiry
          TextField(
            controller: _messageController,
            maxLines: 2,
            style: TextStyle(color: AppColors.textColor(context)),
            decoration: InputDecoration(
              labelText: 'Invitation Message (Optional)',
              hintText: 'Please review and execute by end of week...',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              filled: true,
              fillColor: AppColors.inputFillColor(context),
            ),
          ),
          const SizedBox(height: 14),

          // Expiry Selector
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.surfaceCardColor(context),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.borderColor(context)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Link Expiration:',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                ),
                DropdownButton<int>(
                  value: _expiresInDays,
                  underline: const SizedBox(),
                  items: const [
                    DropdownMenuItem(value: 7, child: Text('7 Days')),
                    DropdownMenuItem(
                      value: 14,
                      child: Text('14 Days (Default)'),
                    ),
                    DropdownMenuItem(value: 30, child: Text('30 Days')),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _expiresInDays = v);
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),

          // Send Request Button
          ElevatedButton(
            onPressed: _isSubmitting ? null : _submitRequest,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              padding: const EdgeInsets.symmetric(vertical: 16),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: _isSubmitting
                ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(
                      color: Colors.white,
                      strokeWidth: 2,
                    ),
                  )
                : const Text(
                    'Send Signature Request',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  String _formatSyncTime(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    final s = dt.second.toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  Widget _buildTrackRequestsTab() {
    return Column(
      children: [
        // Filter Chips Bar
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              _buildFilterChip('ALL', 'All'),
              _buildFilterChip('SENT', 'Sent'),
              _buildFilterChip('VIEWED', 'Viewed'),
              _buildFilterChip('PARTIALLY_SIGNED', 'Partially Signed'),
              _buildFilterChip('COMPLETED', 'Completed'),
              _buildFilterChip('DECLINED', 'Declined'),
              _buildFilterChip('EXPIRED', 'Expired'),
            ],
          ),
        ),

        // Live sync bar
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                _lastSyncedAt != null
                    ? 'Last updated: ${_formatSyncTime(_lastSyncedAt!)} • Auto-refresh (12s)'
                    : 'Auto-refresh (12s)',
                style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
              ),
              IconButton(
                icon: const Icon(
                  Icons.refresh_rounded,
                  size: 18,
                  color: AppColors.primary,
                ),
                tooltip: 'Refresh Now',
                constraints: const BoxConstraints(),
                padding: EdgeInsets.zero,
                onPressed: _loadDashboardRequests,
              ),
            ],
          ),
        ),

        if (_dashboardError != null && _trackRequests.isNotEmpty)
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFFFEF2F2),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFFECACA)),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.wifi_off_rounded,
                  size: 16,
                  color: Color(0xFFB91C1C),
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Unable to refresh status from server. Showing last synced data.',
                    style: TextStyle(fontSize: 11, color: Color(0xFF991B1B)),
                  ),
                ),
                TextButton(
                  onPressed: _loadDashboardRequests,
                  child: const Text('Retry', style: TextStyle(fontSize: 11)),
                ),
              ],
            ),
          ),

        // List
        Expanded(
          child: _isLoadingDashboard
              ? const Center(child: CircularProgressIndicator())
              : _dashboardError != null && _trackRequests.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.cloud_off_rounded,
                          size: 48,
                          color: AppColors.errorColor(context),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Could not load signature requests',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: AppColors.textColor(context),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _dashboardError!,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondaryColor(context),
                          ),
                        ),
                        const SizedBox(height: 14),
                        ElevatedButton.icon(
                          onPressed: _loadDashboardRequests,
                          icon: const Icon(
                            Icons.refresh,
                            color: Colors.white,
                            size: 18,
                          ),
                          label: const Text(
                            'Retry',
                            style: TextStyle(color: Colors.white),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              : _trackRequests.isEmpty
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.inbox, size: 48, color: Colors.grey.shade400),
                      const SizedBox(height: 12),
                      const Text(
                        'No signature requests found',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF64748B),
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Send a signature request to track its real-time audit trail.',
                        style: TextStyle(
                          fontSize: 12,
                          color: Color(0xFF94A3B8),
                        ),
                      ),
                    ],
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _loadDashboardRequests,
                  child: ListView.builder(
                    padding: const EdgeInsets.all(14),
                    itemCount: _trackRequests.length,
                    itemBuilder: (ctx, idx) {
                      final req = _trackRequests[idx];
                      final signedCount = req.recipients
                          .where((r) => r.status == RecipientStatus.signed)
                          .length;

                      return InkWell(
                        onTap: () async {
                          _showRequestDetailsSheet(req);
                          await _loadDashboardRequests(silent: true);
                        },
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 12),
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceCardColor(context),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: AppColors.borderColor(context),
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.04),
                                blurRadius: 6,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    child: Text(
                                      req.title,
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 15,
                                        color: AppColors.textColor(context),
                                      ),
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: _getStatusColor(req.status)
                                          .withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Text(
                                      req.status.displayName,
                                      style: TextStyle(
                                        color: _getStatusColor(req.status),
                                        fontWeight: FontWeight.bold,
                                        fontSize: 11,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'Recipients: $signedCount/${req.recipients.length} signed  •  ${req.originalFileName}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: AppColors.textSecondaryColor(context),
                                ),
                              ),
                              if (req.recipients.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  children: req.recipients.map((r) {
                                    final emailState = req.emailStatusFor(
                                      r.email,
                                    );
                                    final emailTag = emailState == 'ACCEPTED'
                                        ? 'SMTP Accepted'
                                        : emailState == 'FAILED'
                                        ? 'Email Failed'
                                        : 'Email Pending';
                                    return Text(
                                      '${r.email} (${r.status.name.toUpperCase()} • $emailTag)',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: AppColors.textSecondaryColor(
                                          context,
                                        ),
                                      ),
                                    );
                                  }).toList(),
                                ),
                              ],
                              const SizedBox(height: 8),
                              LinearProgressIndicator(
                                value: req.recipients.isNotEmpty
                                    ? signedCount / req.recipients.length
                                    : 0,
                                backgroundColor: AppColors.surfaceMutedColor(
                                  context,
                                ),
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  _getStatusColor(req.status),
                                ),
                                minHeight: 4,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildFilterChip(String key, String label) {
    final selected = _statusFilter == key;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: FilterChip(
        label: Text(label),
        selected: selected,
        onSelected: (_) {
          setState(() => _statusFilter = key);
          _loadDashboardRequests();
        },
        selectedColor: AppColors.primary.withValues(alpha: 0.15),
        labelStyle: TextStyle(
          color: selected
              ? AppColors.primaryColor(context)
              : AppColors.textSecondaryColor(context),
          fontWeight: selected ? FontWeight.bold : FontWeight.normal,
          fontSize: 12,
        ),
      ),
    );
  }
}
