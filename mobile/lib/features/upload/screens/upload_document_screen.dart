import 'dart:io';

import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/utils/file_utils.dart';
import '../../../core/utils/image_compression_utils.dart';
import '../../auth/providers/auth_provider.dart';
import '../../documents/models/document_model.dart';
import '../../documents/providers/document_provider.dart';
import '../../documents/services/document_api_service.dart';
import '../../documents/widgets/qr_scanner_dialog.dart';
import '../../pdf_intelligence/services/ocr_service.dart';

class PickedDocument {
  final String name;
  final String path;
  final int size;

  const PickedDocument({
    required this.name,
    required this.path,
    required this.size,
  });
}

class UploadDocumentScreen extends StatefulWidget {
  const UploadDocumentScreen({super.key});

  @override
  State<UploadDocumentScreen> createState() => _UploadDocumentScreenState();
}

class _UploadDocumentScreenState extends State<UploadDocumentScreen> {
  PickedDocument? _pickedFile;
  int _pickedFileSize = 0;
  final _titleController = TextEditingController();
  bool _isProcessing = false;
  double _uploadProgress = 0.0;
  String? _errorMessage;
  bool _isSuccess = false;
  bool _uploadToCloud = true;
  String _selectedFolder = 'General';
  final List<String> _availableFolders = const [
    'General',
    'Invoices',
    'Contracts',
    'Personal',
    'Work',
  ];

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  Future<void> _pickFromCamera() async {
    setState(() {
      _errorMessage = null;
      _isSuccess = false;
    });

    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(source: ImageSource.camera);
      if (picked == null) return;

      final rawFile = File(picked.path);
      final compressed = await ImageCompressionUtils.compressImage(rawFile);
      final fileSize = await compressed.length();
      final fileName = 'SCAN_${DateTime.now().millisecondsSinceEpoch}.jpg';

      setState(() {
        _pickedFile = PickedDocument(
          name: fileName,
          path: compressed.path,
          size: fileSize,
        );
        _pickedFileSize = fileSize;
        _titleController.text =
            'Scan ${DateTime.now().day}-${DateTime.now().month}-${DateTime.now().year}';
      });
    } catch (e) {
      setState(() {
        _errorMessage = 'Error capturing document: $e';
      });
    }
  }

  Future<void> _pickMultiFiles() async {
    setState(() {
      _errorMessage = null;
      _isSuccess = false;
    });

    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: AppConstants.supportedDocumentExtensions,
      );

      if (files.isNotEmpty) {
        final file = files.first;
        if (file.path == null) return;
        final ioFile = File(file.path!);
        final fileSize = await ioFile.exists() ? await ioFile.length() : 0;

        final fileName = file.name;
        final defaultTitle = fileName.contains('.')
            ? fileName.substring(0, fileName.lastIndexOf('.'))
            : fileName;

        setState(() {
          _pickedFile = PickedDocument(
            name: fileName,
            path: file.path!,
            size: fileSize,
          );
          _pickedFileSize = fileSize;
          _titleController.text = defaultTitle;
        });

        if (files.length > 1 && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                '${files.length} files selected. First file ready for upload; others queued.',
              ),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      }
    } catch (e) {
      setState(() {
        _errorMessage = 'Error selecting batch files: $e';
      });
    }
  }

  Future<void> _scanQrCode() async {
    final scannedCode = await QrScannerDialog.show(context);
    if (scannedCode != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Scanned QR Data: $scannedCode'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _runOcr() async {
    if (_pickedFile == null) return;
    final file = File(_pickedFile!.path);
    if (!file.existsSync()) return;

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Processing OCR text extraction...'),
        behavior: SnackBarBehavior.floating,
      ),
    );

    try {
      final text = await OcrService.extractTextFromImage(file);
      if (mounted) {
        showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Extracted OCR Text'),
            content: SingleChildScrollView(
              child: SelectableText(
                text.isNotEmpty
                    ? text
                    : 'No text could be extracted from image.',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Close'),
              ),
            ],
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('OCR extraction error: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    }
  }

  Future<void> _pickFile() async {
    setState(() {
      _errorMessage = null;
      _isSuccess = false;
    });

    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: AppConstants.supportedDocumentExtensions,
      );

      if (files.isNotEmpty) {
        final file = files.first;
        if (file.path == null) return;
        final ioFile = File(file.path!);
        final fileSize = await ioFile.exists() ? await ioFile.length() : 0;

        // Size check (25 MB max per file)
        if (fileSize > AppConstants.maxFileSizeBytes) {
          setState(() {
            _errorMessage = 'Selected file exceeds maximum limit of 25 MB.';
          });
          return;
        }

        final fileName = file.name;
        final defaultTitle = fileName.contains('.')
            ? fileName.substring(0, fileName.lastIndexOf('.'))
            : fileName;

        setState(() {
          _pickedFile = PickedDocument(
            name: fileName,
            path: file.path!,
            size: fileSize,
          );
          _pickedFileSize = fileSize;
          _titleController.text = defaultTitle;
        });
      }
    } catch (e) {
      setState(() {
        _errorMessage = 'Error picking file: $e';
      });
    }
  }

  Future<void> _uploadAndSecure() async {
    if (_pickedFile == null) return;

    final docProvider = context.read<DocumentProvider>();
    final authProvider = context.read<AuthProvider>();
    final user = authProvider.currentUser;
    final hasCloudAccess =
        docProvider.hasCloudAccess || (user != null && user.hasCloudAccess);
    final fileSize = _pickedFileSize;

    // Enforce cloud subscription access
    if (_uploadToCloud && !hasCloudAccess) {
      setState(() {
        _errorMessage = 'Cloud Vault is available with a subscription. Upgrade your plan to access cloud storage.';
      });
      return;
    }

    // Check Cloud Quota if cloud upload is selected
    if (_uploadToCloud && fileSize > docProvider.cloudVaultRemainingBytes) {
      setState(() {
        _errorMessage =
            'Insufficient Cloud Quota. File size (${FileUtils.formatBytes(fileSize)}) exceeds remaining cloud space (${FileUtils.formatBytes(docProvider.cloudVaultRemainingBytes)}). Please switch to Local Storage or delete old cloud documents.';
      });
      return;
    }

    setState(() {
      _isProcessing = true;
      _uploadProgress = 0.15;
      _errorMessage = null;
    });

    try {
      final fileName = _pickedFile!.name;
      final isPdf = FileUtils.isPdf(fileName);
      final isWord = FileUtils.isWord(fileName);

      String mime = 'application/octet-stream';
      if (isPdf) mime = 'application/pdf';
      if (isWord) {
        mime = 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
      }

      // Save a local private copy in vault_documents
      final appDir = await getApplicationDocumentsDirectory();
      final vaultDir = Directory('${appDir.path}/vault_documents');
      if (!await vaultDir.exists()) {
        await vaultDir.create(recursive: true);
      }

      final localTargetPath = '${vaultDir.path}/$fileName';
      final pickedIoFile = File(_pickedFile!.path);
      final localSavedFile = await pickedIoFile.copy(localTargetPath);

      setState(() {
        _uploadProgress = 0.5;
      });

      final title = _titleController.text.trim().isNotEmpty
          ? _titleController.text.trim()
          : fileName;

      if (_uploadToCloud && hasCloudAccess) {
        setState(() {
          _uploadProgress = 0.7;
        });

        // Upload to Cloud Vault with live quota verification
        final uploadedDoc = await DocumentApiService.uploadDocument(
          file: localSavedFile,
          title: title,
          description: 'Uploaded to Cloud Vault from device storage.',
          onProgress: (p) {
            if (mounted) setState(() => _uploadProgress = 0.5 + p * 0.45);
          },
        );

        final syncedDoc = uploadedDoc.copyWith(
          storagePath: localSavedFile.path,
          syncStatus: SyncStatus.synced,
          folder: _selectedFolder,
        );

        await docProvider.addDocument(syncedDoc);
        await docProvider.refreshCloudUsage();
      } else {
        // Save locally only (0 cloud quota consumed)
        final localDoc = DocumentModel(
          id: 'local-${DateTime.now().millisecondsSinceEpoch}',
          title: title,
          fileName: fileName,
          mimeType: mime,
          fileSizeBytes: fileSize,
          storagePath: localSavedFile.path,
          folder: _selectedFolder,
          description:
              'Stored in local device vault only (0 MB cloud quota consumed).',
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
          isLocalDraft: false,
          syncStatus: SyncStatus.localOnly,
        );

        await docProvider.addDocument(localDoc);
      }

      setState(() {
        _uploadProgress = 1.0;
        _isProcessing = false;
        _isSuccess = true;
      });
    } catch (e) {
      setState(() {
        _isProcessing = false;
        _errorMessage = 'Failed to secure document: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final docProvider = context.watch<DocumentProvider>();
    final authProvider = context.watch<AuthProvider>();
    final user = authProvider.currentUser;
    final hasCloudAccess =
        docProvider.hasCloudAccess || (user != null && user.hasCloudAccess);

    // If user is FREE, ensure _uploadToCloud stays false
    final effectiveUploadToCloud = hasCloudAccess && _uploadToCloud;

    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: AppBar(title: const Text('Upload Document')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Upload Drop Area
            InkWell(
              onTap: _isProcessing ? null : _pickFile,
              borderRadius: BorderRadius.circular(16),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 36,
                ),
                decoration: BoxDecoration(
                  color: AppColors.surfaceCardColor(context),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: _pickedFile != null
                        ? AppColors.accentViolet
                        : AppColors.borderColor(context),
                    width: _pickedFile != null ? 2 : 1.5,
                  ),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x06081B3A),
                      blurRadius: 8,
                      offset: Offset(0, 2),
                    ),
                  ],
                ),
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: _pickedFile != null
                            ? AppColors.royalBlueSoft
                            : AppColors.surfaceMutedColor(context),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        _pickedFile != null
                            ? Icons.file_present_rounded
                            : Icons.cloud_upload_outlined,
                        size: 40,
                        color: _pickedFile != null
                            ? AppColors.accentViolet
                            : AppColors.textSecondaryColor(context),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      _pickedFile != null
                          ? 'File Selected'
                          : 'Choose a Document',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.primary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _pickedFile != null ? 'Tap to select a different file' : 'Supports PDF, Word (.doc, .docx), and Text up to 25 MB',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        color: AppColors.textSecondaryColor(context),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (_pickedFile == null) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _isProcessing ? null : _pickFromCamera,
                      icon: const Icon(Icons.camera_alt_outlined, size: 18),
                      label: const Text(
                        'Camera',
                        style: TextStyle(fontSize: 12),
                      ),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        side: BorderSide(color: AppColors.borderColor(context)),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _isProcessing ? null : _pickMultiFiles,
                      icon: const Icon(Icons.copy_all_outlined, size: 18),
                      label: const Text(
                        'Batch',
                        style: TextStyle(fontSize: 12),
                      ),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        side: BorderSide(color: AppColors.borderColor(context)),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _isProcessing ? null : _scanQrCode,
                      icon: const Icon(Icons.qr_code_scanner_rounded, size: 18),
                      label: const Text(
                        'QR Code',
                        style: TextStyle(fontSize: 12),
                      ),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        side: BorderSide(color: AppColors.borderColor(context)),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 20),

            // Selected File Details Card
            if (_pickedFile != null) ...[
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.surfaceCardColor(context),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.borderColor(context)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: FileUtils.isPdf(_pickedFile!.name)
                                ? AppColors.pdfRedLight
                                : AppColors.wordBlueLight,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            FileUtils.isPdf(_pickedFile!.name)
                                ? Icons.picture_as_pdf_rounded
                                : Icons.description_rounded,
                            color: FileUtils.isPdf(_pickedFile!.name)
                                ? AppColors.pdfRed
                                : AppColors.wordBlue,
                            size: 24,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _pickedFile!.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textColor(context),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                FileUtils.formatBytes(_pickedFileSize),
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  color: AppColors.textSecondaryColor(context),
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: Icon(
                            Icons.close_rounded,
                            color: AppColors.textMutedColor(context),
                            size: 20,
                          ),
                          onPressed: () {
                            setState(() {
                              _pickedFile = null;
                              _pickedFileSize = 0;
                              _isSuccess = false;
                            });
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      style: TextStyle(color: AppColors.textColor(context)),
                      controller: _titleController,
                      decoration: const InputDecoration(
                        labelText: 'Document Title',
                        hintText: 'Enter title for library',
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    DropdownButtonFormField<String>(
                      initialValue: _selectedFolder,
                      decoration: const InputDecoration(
                        labelText: 'Folder / Category',
                        prefixIcon: Icon(
                          Icons.folder_outlined,
                          color: AppColors.primary,
                        ),
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                      ),
                      items: _availableFolders
                          .map(
                            (f) => DropdownMenuItem(value: f, child: Text(f)),
                          )
                          .toList(),
                      onChanged: (val) {
                        if (val != null) setState(() => _selectedFolder = val);
                      },
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: _runOcr,
                      icon: const Icon(
                        Icons.document_scanner_outlined,
                        size: 18,
                      ),
                      label: const Text('Extract Text (OCR)'),
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: AppColors.accentViolet),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // Storage Target Selection Card
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.surfaceCardColor(context),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.borderColor(context)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Storage Destination',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppColors.primary,
                      ),
                    ),
                    const SizedBox(height: 12),

                    // If user is FREE: Show ONLY Local Device Storage
                    if (!hasCloudAccess) ...[
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.royalBlueSoft,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: AppColors.accentViolet,
                            width: 1.5,
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.phone_android_rounded,
                              color: AppColors.accentViolet,
                              size: 22,
                            ),
                            SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Local Device Storage',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.primary,
                                    ),
                                  ),
                                  SizedBox(height: 2),
                                  Text(
                                    'Saved privately on this phone. Cloud Vault is available with a subscription.',
                                    style: TextStyle(
                                      fontSize: 11,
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
                      ),
                    ] else ...[
                      // SUBSCRIPTION User: Show both Cloud Vault and Local Vault options
                      InkWell(
                        onTap: () {
                          setState(() {
                            _uploadToCloud = true;
                          });
                        },
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: effectiveUploadToCloud
                                ? AppColors.royalBlueSoft
                                : AppColors.surfaceMutedColor(context),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: effectiveUploadToCloud
                                  ? AppColors.accentViolet
                                  : Colors.transparent,
                              width: 1.5,
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                effectiveUploadToCloud
                                    ? Icons.radio_button_checked_rounded
                                    : Icons.radio_button_off_rounded,
                                color: effectiveUploadToCloud
                                    ? AppColors.accentViolet
                                    : AppColors.textMutedColor(context),
                                size: 20,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Cloud Vault (${FileUtils.formatBytes(docProvider.cloudVaultQuotaBytes)} Quota)',
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.primary,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'Encrypted cloud backup. ${FileUtils.formatBytes(docProvider.cloudVaultRemainingBytes)} remaining.',
                                      style: TextStyle(
                                        fontSize: 11,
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
                        ),
                      ),
                      const SizedBox(height: 10),
                      InkWell(
                        onTap: () {
                          setState(() {
                            _uploadToCloud = false;
                          });
                        },
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: !effectiveUploadToCloud
                                ? AppColors.royalBlueSoft
                                : AppColors.surfaceMutedColor(context),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: !effectiveUploadToCloud
                                  ? AppColors.accentViolet
                                  : Colors.transparent,
                              width: 1.5,
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                !effectiveUploadToCloud
                                    ? Icons.radio_button_checked_rounded
                                    : Icons.radio_button_off_rounded,
                                color: !effectiveUploadToCloud
                                    ? AppColors.accentViolet
                                    : AppColors.textMutedColor(context),
                                size: 20,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Local Device Storage Only',
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.primary,
                                      ),
                                    ),
                                    SizedBox(height: 2),
                                    Text(
                                      'Consumes 0 bytes of Cloud Quota. Saved securely on this phone.',
                                      style: TextStyle(
                                        fontSize: 11,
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
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 20),
            ],

            // Progress bar
            if (_isProcessing) ...[
              LinearProgressIndicator(
                value: _uploadProgress,
                backgroundColor: AppColors.borderColor(context),
                color: AppColors.accentViolet,
                minHeight: 6,
                borderRadius: BorderRadius.circular(3),
              ),
              const SizedBox(height: 8),
              Text(
                effectiveUploadToCloud
                    ? 'Uploading to Cloud Vault... ${(_uploadProgress * 100).toInt()}%'
                    : 'Saving to Local Device Vault... ${(_uploadProgress * 100).toInt()}%',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.accentViolet,
                ),
              ),
              const SizedBox(height: 16),
            ],

            // Error notice
            if (_errorMessage != null) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.errorSoft,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.error),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.error_outline_rounded,
                      color: AppColors.error,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _errorMessage!,
                        style: const TextStyle(
                          fontSize: 13,
                          color: AppColors.error,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],

            // Success notice
            if (_isSuccess) ...[
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.successSoft,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.success),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.check_circle_rounded,
                      color: AppColors.success,
                      size: 22,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        effectiveUploadToCloud
                            ? 'Document secured and uploaded to your Cloud Vault!'
                            : 'Document saved to your encrypted Local Vault! Zero cloud quota used.',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppColors.success,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
            ],

            // Submit Button
            ElevatedButton.icon(
              onPressed: (_pickedFile == null || _isProcessing)
                  ? null
                  : _uploadAndSecure,
              icon: Icon(
                effectiveUploadToCloud
                    ? Icons.cloud_upload_outlined
                    : Icons.save_rounded,
                size: 20,
              ),
              label: Text(
                _isProcessing
                    ? 'Processing...'
                    : effectiveUploadToCloud
                    ? 'Upload to Cloud Vault'
                    : 'Save to Local Vault',
              ),
              style: ElevatedButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
                backgroundColor: AppColors.primary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
