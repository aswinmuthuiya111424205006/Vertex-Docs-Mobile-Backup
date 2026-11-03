import 'package:flutter/material.dart';

import '../../../core/constants/api_endpoints.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/storage/preference_storage.dart';
import '../../auth/services/auth_api_service.dart';

class ServerConfigDialog extends StatefulWidget {
  const ServerConfigDialog({super.key});

  @override
  State<ServerConfigDialog> createState() => _ServerConfigDialogState();
}

class _ServerConfigDialogState extends State<ServerConfigDialog> {
  final _urlController = TextEditingController();
  bool _testingConnection = false;
  String? _statusMessage;
  bool _isSuccess = false;

  @override
  void initState() {
    super.initState();
    _loadCurrentUrl();
  }

  Future<void> _loadCurrentUrl() async {
    final current = await PreferenceStorage.getBaseUrl();
    _urlController.text = current;
  }

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  Future<void> _testConnection() async {
    setState(() {
      _testingConnection = true;
      _statusMessage = null;
    });

    final targetUrl = _urlController.text.trim();
    if (targetUrl.isNotEmpty) {
      await PreferenceStorage.setBaseUrl(targetUrl);
    }

    final result = await AuthApiService.testServerHealthDetailed();

    if (!mounted) return;
    setState(() {
      _testingConnection = false;
      _isSuccess = result.isHealthy;
      _statusMessage = result.message;
    });
  }

  void _applyPreset(String presetUrl) {
    _urlController.text = presetUrl;
    _testConnection();
  }

  Future<void> _saveAndClose() async {
    final targetUrl = _urlController.text.trim();
    if (targetUrl.isNotEmpty) {
      await PreferenceStorage.setBaseUrl(targetUrl);
    }
    if (mounted) {
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Server endpoint configuration updated.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: const Row(
        children: [
          Icon(Icons.router_rounded, color: AppColors.royalBlue),
          SizedBox(width: 10),
          Text(
            'Server Configuration',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Backend API Base URL:',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            TextField(
              controller: _urlController,
              decoration: InputDecoration(
                hintText: 'http://192.168.1.5:5000/api',
                suffixIcon: IconButton(
                  tooltip: 'Reset to default',
                  icon: const Icon(Icons.restart_alt_rounded, size: 20),
                  onPressed: () {
                    _urlController.text = ApiEndpoints.getDefaultBaseUrl();
                  },
                ),
              ),
              style: const TextStyle(fontSize: 14),
            ),
            const SizedBox(height: 10),
            const Text(
              'Quick Presets (Tap to Test):',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                ActionChip(
                  avatar: const Icon(Icons.usb_rounded, size: 16),
                  label: const Text('USB Cable (ADB Reverse)', style: TextStyle(fontSize: 11)),
                  onPressed: () => _applyPreset('http://127.0.0.1:5000/api'),
                ),
                ActionChip(
                  avatar: const Icon(Icons.wifi_rounded, size: 16),
                  label: const Text('Wi-Fi (192.168.1.5)', style: TextStyle(fontSize: 11)),
                  onPressed: () => _applyPreset('http://192.168.1.5:5000/api'),
                ),
                ActionChip(
                  avatar: const Icon(Icons.phone_android_rounded, size: 16),
                  label: const Text('Emulator (10.0.2.2)', style: TextStyle(fontSize: 11)),
                  onPressed: () => _applyPreset('http://10.0.2.2:5000/api'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            const Text(
              'Note: When using USB, run "adb reverse tcp:5000 tcp:5000" on your PC. When using Wi-Fi, ensure Windows Firewall permits port 5000.',
              style: TextStyle(
                fontSize: 11,
                color: AppColors.textSecondary,
                height: 1.3,
              ),
            ),
            const SizedBox(height: 14),
            if (_statusMessage != null) ...[
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: _isSuccess
                      ? AppColors.successSoft
                      : AppColors.errorSoft,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: _isSuccess ? AppColors.success : AppColors.error,
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      _isSuccess
                          ? Icons.check_circle_rounded
                          : Icons.error_outline_rounded,
                      color: _isSuccess ? AppColors.success : AppColors.error,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _statusMessage!,
                        style: TextStyle(
                          fontSize: 12,
                          color: _isSuccess
                              ? AppColors.success
                              : AppColors.error,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
            OutlinedButton.icon(
              onPressed: _testingConnection ? null : _testConnection,
              icon: _testingConnection
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.network_ping_rounded, size: 18),
              label: Text(
                _testingConnection ? 'Testing...' : 'Test Connection',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: _saveAndClose,
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.navyPrimary,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
          child: const Text('Save & Apply'),
        ),
      ],
    );
  }
}
