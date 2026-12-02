import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/config/api_config.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/localization/app_localizations.dart';
import '../../../core/storage/preference_storage.dart';
import '../../auth/services/auth_api_service.dart';

class ServerConfigDialog extends StatefulWidget {
  const ServerConfigDialog({super.key});

  static Future<void> show(BuildContext context) {
    return showDialog(
      context: context,
      barrierDismissible: true,
      builder: (_) => const ServerConfigDialog(),
    );
  }

  @override
  State<ServerConfigDialog> createState() => _ServerConfigDialogState();
}

class _ServerConfigDialogState extends State<ServerConfigDialog> {
  ConnectionMode _selectedMode = ConnectionMode.production;
  final TextEditingController _urlController = TextEditingController();
  final TextEditingController _wifiIpController = TextEditingController();

  bool _testingConnection = false;
  ServerHealthResult? _healthResult;
  String? _currentlyActiveUrl;

  @override
  void initState() {
    super.initState();
    _loadCurrentSettings();
  }

  Future<void> _loadCurrentSettings() async {
    final activeUrl = await PreferenceStorage.getBaseUrl();
    final mode = await PreferenceStorage.getConnectionMode();
    final wifiIp = await PreferenceStorage.getHostWifiIp();

    if (!mounted) return;
    setState(() {
      _currentlyActiveUrl = activeUrl;
      _selectedMode = mode;
      _wifiIpController.text = wifiIp;
      _urlController.text = activeUrl;
    });
  }

  @override
  void dispose() {
    _urlController.dispose();
    _wifiIpController.dispose();
    super.dispose();
  }

  String _computeTargetUrl() {
    switch (_selectedMode) {
      case ConnectionMode.production:
        return ApiConfig.productionDefaultUrl;
      case ConnectionMode.usb:
        return ApiConfig.usbDefaultUrl;
      case ConnectionMode.wifi:
        final ip = _wifiIpController.text.trim().isEmpty
            ? ApiConfig.wifiDefaultHostIp
            : _wifiIpController.text.trim();
        return ApiConfig.buildWifiUrl(ip);
      case ConnectionMode.emulator:
        return ApiConfig.emulatorDefaultUrl;
      case ConnectionMode.custom:
        return ApiConfig.normalizeUrl(_urlController.text);
    }
  }

  void _onModeChanged(ConnectionMode mode) {
    setState(() {
      _selectedMode = mode;
      _healthResult = null;
      if (mode == ConnectionMode.production) {
        _urlController.text = ApiConfig.productionDefaultUrl;
      } else if (mode == ConnectionMode.usb) {
        _urlController.text = ApiConfig.usbDefaultUrl;
      } else if (mode == ConnectionMode.wifi) {
        final ip = _wifiIpController.text.trim().isEmpty
            ? ApiConfig.wifiDefaultHostIp
            : _wifiIpController.text.trim();
        _urlController.text = ApiConfig.buildWifiUrl(ip);
      } else if (mode == ConnectionMode.emulator) {
        _urlController.text = ApiConfig.emulatorDefaultUrl;
      }
    });
  }

  Future<void> _testConnection() async {
    final targetUrl = _computeTargetUrl();

    setState(() {
      _testingConnection = true;
      _healthResult = null;
    });

    final result = await AuthApiService.testServerHealthDetailed(
      baseUrl: targetUrl,
      timeout: const Duration(seconds: 10),
    );

    if (!mounted) return;
    setState(() {
      _testingConnection = false;
      _healthResult = result;
    });
  }

  Future<void> _saveAndApply() async {
    final targetUrl = _computeTargetUrl();

    if (_selectedMode == ConnectionMode.wifi) {
      final ip = _wifiIpController.text.trim();
      if (ip.isNotEmpty) {
        await PreferenceStorage.setHostWifiIp(ip);
      }
    }

    await PreferenceStorage.setConnectionConfig(
      url: targetUrl,
      mode: _selectedMode,
    );

    if (mounted) {
      setState(() {
        _currentlyActiveUrl = targetUrl;
      });
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(
                Icons.check_circle_rounded,
                color: Colors.white,
                size: 20,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Connected to ${_selectedMode.shortLabel}: $targetUrl',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          backgroundColor: AppColors.success,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 4),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final dialogBg = isDark ? AppColors.darkSurface : Colors.white;
    final cardBg = isDark ? AppColors.darkSurfaceCard : AppColors.surface;
    final cardBorder = isDark ? AppColors.darkBorder : AppColors.border;
    final textColor = isDark ? AppColors.darkTextPrimary : AppColors.text;
    final secondaryTextColor = isDark
        ? AppColors.darkTextSecondary
        : AppColors.textSecondary;

    final targetUrl = _computeTargetUrl();
    final isCurrentlyActive = _currentlyActiveUrl == targetUrl;

    return Dialog(
      backgroundColor: dialogBg,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF28254A)
                          : AppColors.primarySoft,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      Icons.dns_rounded,
                      color: isDark
                          ? const Color(0xFFB39DDB)
                          : AppColors.primary,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          context.l10n.backendConnectivity,
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: textColor,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          context.l10n.configureConnectionToServer,
                          style: TextStyle(
                            fontSize: 12,
                            color: secondaryTextColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: Icon(
                      Icons.close_rounded,
                      color: secondaryTextColor,
                      size: 20,
                    ),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 18),

              // Active Mode Indicator
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: cardBorder),
                ),
                child: Row(
                  children: [
                    Icon(
                      isCurrentlyActive
                          ? Icons.check_circle_rounded
                          : Icons.info_outline_rounded,
                      size: 18,
                      color: isCurrentlyActive
                          ? AppColors.success
                          : (isDark
                                ? const Color(0xFFB39DDB)
                                : AppColors.primary),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isCurrentlyActive
                                ? 'Active Live API URL (Connected)'
                                : 'Pending Configuration Change',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: isCurrentlyActive
                                  ? AppColors.success
                                  : (isDark
                                        ? const Color(0xFFB39DDB)
                                        : AppColors.primary),
                            ),
                          ),
                          Text(
                            isCurrentlyActive
                                ? (_currentlyActiveUrl ?? targetUrl)
                                : 'Target: $targetUrl\n(Current: ${_currentlyActiveUrl ?? 'None'})',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: textColor,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Mode Selection Tabs
              Text(
                context.l10n.selectConnectionMode,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: textColor,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _buildModeChip(
                    mode: ConnectionMode.production,
                    label: 'Cloud (Render)',
                    icon: Icons.cloud_done_rounded,
                    isDark: isDark,
                  ),
                  _buildModeChip(
                    mode: ConnectionMode.usb,
                    label: 'USB (ADB)',
                    icon: Icons.usb_rounded,
                    isDark: isDark,
                  ),
                  _buildModeChip(
                    mode: ConnectionMode.wifi,
                    label: 'Wi-Fi (LAN)',
                    icon: Icons.wifi_rounded,
                    isDark: isDark,
                  ),
                  _buildModeChip(
                    mode: ConnectionMode.emulator,
                    label: 'Emulator',
                    icon: Icons.phone_android_rounded,
                    isDark: isDark,
                  ),
                  _buildModeChip(
                    mode: ConnectionMode.custom,
                    label: 'Custom',
                    icon: Icons.edit_note_rounded,
                    isDark: isDark,
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // Mode Specific Controls & Instructions
              if (_selectedMode == ConnectionMode.production) ...[
                _buildModeInstructionCard(
                  title: 'Render Cloud Backend (Production)',
                  description: 'Direct HTTPS connection to the live Render deployment.\nPostgreSQL Database • Multi-User Isolation • Cloud Vault Synchronized.',
                  commandToCopy: null,
                  icon: Icons.cloud_done_rounded,
                  isDark: isDark,
                ),
              ] else if (_selectedMode == ConnectionMode.usb) ...[
                _buildModeInstructionCard(
                  title: 'USB Cable Connection (Fastest & Most Reliable)',
                  description: 'Requires USB debugging enabled on your OnePlus phone.\nRun this command once on your PC terminal:',
                  commandToCopy: 'adb reverse tcp:5000 tcp:5000',
                  icon: Icons.cable_rounded,
                  isDark: isDark,
                ),
              ] else if (_selectedMode == ConnectionMode.wifi) ...[
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF232042)
                        : AppColors.primarySoft.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isDark
                          ? const Color(0xFF3B3568)
                          : AppColors.primary.withValues(alpha: 0.2),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.wifi_rounded,
                            size: 16,
                            color: isDark
                                ? const Color(0xFFB39DDB)
                                : AppColors.primary,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'Host PC LAN IP Address',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: isDark
                                  ? const Color(0xFFD1C4E9)
                                  : AppColors.primary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _wifiIpController,
                        keyboardType: TextInputType.datetime,
                        style: TextStyle(
                          fontSize: 14,
                          color: textColor,
                          fontWeight: FontWeight.w600,
                        ),
                        decoration: InputDecoration(
                          hintText: '192.168.1.6',
                          hintStyle: TextStyle(
                            color: secondaryTextColor.withValues(alpha: 0.6),
                            fontSize: 14,
                          ),
                          isDense: true,
                          filled: true,
                          fillColor: isDark
                              ? const Color(0xFF141226)
                              : Colors.white,
                          prefixIcon: Icon(
                            Icons.laptop_rounded,
                            size: 18,
                            color: secondaryTextColor,
                          ),
                          suffixIcon: IconButton(
                            tooltip: 'Reset to default PC IP',
                            icon: const Icon(
                              Icons.restart_alt_rounded,
                              size: 20,
                            ),
                            onPressed: () {
                              _wifiIpController.text =
                                  ApiConfig.wifiDefaultHostIp;
                              setState(() {
                                _healthResult = null;
                              });
                            },
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 12,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide(color: cardBorder),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide(color: cardBorder),
                          ),
                        ),
                        onChanged: (_) {
                          setState(() {
                            _healthResult = null;
                          });
                        },
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Target: http://${_wifiIpController.text.trim().isEmpty ? ApiConfig.wifiDefaultHostIp : _wifiIpController.text.trim()}:5000/api',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: secondaryTextColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ] else if (_selectedMode == ConnectionMode.emulator) ...[
                _buildModeInstructionCard(
                  title: 'Android Studio Emulator (10.0.2.2)',
                  description: 'Routes traffic through the Android emulator virtual gateway to port 5000 on your host PC.',
                  icon: Icons.developer_mode_rounded,
                  isDark: isDark,
                ),
              ] else ...[
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Custom Backend URL:',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: textColor,
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: _urlController,
                      style: TextStyle(
                        fontSize: 13,
                        color: textColor,
                        fontWeight: FontWeight.w600,
                      ),
                      decoration: InputDecoration(
                        hintText: 'http://192.168.1.6:5000/api',
                        hintStyle: TextStyle(
                          color: secondaryTextColor.withValues(alpha: 0.6),
                          fontSize: 13,
                        ),
                        isDense: true,
                        filled: true,
                        fillColor: isDark
                            ? const Color(0xFF141226)
                            : Colors.white,
                        prefixIcon: Icon(
                          Icons.link_rounded,
                          size: 18,
                          color: secondaryTextColor,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide(color: cardBorder),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide(color: cardBorder),
                        ),
                      ),
                      onChanged: (_) {
                        setState(() {
                          _healthResult = null;
                        });
                      },
                    ),
                  ],
                ),
              ],

              const SizedBox(height: 16),

              // Health Status Result Box
              if (_healthResult != null) ...[
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: _healthResult!.isHealthy
                        ? (isDark
                              ? const Color(0xFF122E22)
                              : AppColors.successSoft)
                        : (isDark
                              ? const Color(0xFF33161C)
                              : AppColors.errorSoft),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: _healthResult!.isHealthy
                          ? AppColors.success
                          : AppColors.error,
                      width: 1.2,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Header Row
                      Row(
                        children: [
                          Icon(
                            _healthResult!.isHealthy
                                ? Icons.check_circle_rounded
                                : Icons.error_outline_rounded,
                            color: _healthResult!.isHealthy
                                ? AppColors.success
                                : AppColors.error,
                            size: 22,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _healthResult!.isHealthy
                                  ? 'Connected Successfully (HTTP 200)'
                                  : (_healthResult!.failureTitle ??
                                        'Connection Failed'),
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: _healthResult!.isHealthy
                                    ? AppColors.success
                                    : AppColors.error,
                              ),
                            ),
                          ),
                          if (_healthResult!.responseTimeMs != null)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? const Color(0xFF1E1B38)
                                    : Colors.white,
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: cardBorder,
                                  width: 0.8,
                                ),
                              ),
                              child: Text(
                                '${_healthResult!.responseTimeMs}ms',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: textColor,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),

                      // Diagnostic Status Chips
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          _buildDiagnosticBadge(
                            label: _healthResult!.backendRunning
                                ? context.l10n.backendRunning
                                : context.l10n.backendNotRunning,
                            isPositive: _healthResult!.backendRunning,
                            icon: _healthResult!.backendRunning
                                ? Icons.cloud_done_rounded
                                : Icons.cloud_off_rounded,
                            isDark: isDark,
                          ),
                          _buildDiagnosticBadge(
                            label: _healthResult!.databaseConnected
                                ? context.l10n.databaseConnected
                                : context.l10n.databaseUnavailable,
                            isPositive: _healthResult!.databaseConnected,
                            icon: Icons.storage_rounded,
                            isDark: isDark,
                          ),
                          if (_selectedMode == ConnectionMode.usb)
                            _buildDiagnosticBadge(
                              label: _healthResult!.isHealthy
                                  ? context.l10n.adbReverseConfigured
                                  : context.l10n.adbReverseMissing,
                              isPositive: _healthResult!.isHealthy,
                              icon: Icons.usb_rounded,
                              isDark: isDark,
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),

                      // Message & Timestamp
                      Text(
                        _healthResult!.message,
                        style: TextStyle(
                          fontSize: 12,
                          color: _healthResult!.isHealthy
                              ? (isDark
                                    ? const Color(0xFF6EE7B7)
                                    : AppColors.success)
                              : (isDark
                                    ? const Color(0xFFFCA5A5)
                                    : AppColors.error),
                          height: 1.3,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${context.l10n.lastHealthCheck}: ${_formatTime(_healthResult!.checkedAt)}',
                        style: TextStyle(
                          fontSize: 10,
                          color: secondaryTextColor,
                          fontWeight: FontWeight.w500,
                        ),
                      ),

                      // Troubleshooting Tip
                      if (!_healthResult!.isHealthy &&
                          _healthResult!.troubleshootingTip != null) ...[
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF1E1724)
                                : const Color(0xFFFFF7ED),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: isDark
                                  ? const Color(0xFF5A2A38)
                                  : const Color(0xFFFFEDD5),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    Icons.build_rounded,
                                    size: 14,
                                    color: isDark
                                        ? const Color(0xFFFCA5A5)
                                        : const Color(0xFFC2410C),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    'Troubleshooting & Resolution:',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: isDark
                                          ? const Color(0xFFFCA5A5)
                                          : const Color(0xFFC2410C),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                _healthResult!.troubleshootingTip!,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: isDark
                                      ? const Color(0xFFE2E8F0)
                                      : const Color(0xFF7C2D12),
                                  height: 1.35,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 14),
              ],

              // Action Buttons: Test Connection, Retry Connection, Save & Apply
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: isDark
                            ? const Color(0xFFB39DDB)
                            : AppColors.primary,
                        side: BorderSide(
                          color: isDark
                              ? const Color(0xFF6B5B95)
                              : AppColors.primary,
                          width: 1.5,
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: _testingConnection ? null : _testConnection,
                      icon: _testingConnection
                          ? SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  isDark
                                      ? const Color(0xFFB39DDB)
                                      : AppColors.primary,
                                ),
                              ),
                            )
                          : Icon(
                              _healthResult != null && !_healthResult!.isHealthy
                                  ? Icons.refresh_rounded
                                  : Icons.network_ping_rounded,
                              size: 18,
                            ),
                      label: Text(
                        _testingConnection
                            ? 'Testing...'
                            : (_healthResult != null &&
                                      !_healthResult!.isHealthy
                                  ? context.l10n.retryConnection
                                  : context.l10n.testConnection),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: _testingConnection ? null : _saveAndApply,
                      icon: const Icon(Icons.save_rounded, size: 18),
                      label: Text(
                        context.l10n.saveAndApply,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildModeChip({
    required ConnectionMode mode,
    required String label,
    required IconData icon,
    required bool isDark,
  }) {
    final isSelected = _selectedMode == mode;
    final unselectedBg = isDark
        ? AppColors.darkSecondaryCard
        : AppColors.surface;
    final unselectedBorder = isDark ? AppColors.darkBorder : AppColors.border;
    final unselectedText = isDark ? AppColors.darkTextPrimary : AppColors.text;

    return ChoiceChip(
      selected: isSelected,
      onSelected: (selected) {
        if (selected) _onModeChanged(mode);
      },
      avatar: Icon(
        icon,
        size: 16,
        color: isSelected
            ? Colors.white
            : (isDark ? const Color(0xFFB39DDB) : AppColors.primary),
      ),
      label: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
          color: isSelected ? Colors.white : unselectedText,
        ),
      ),
      selectedColor: AppColors.primary,
      backgroundColor: unselectedBg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: isSelected ? AppColors.primary : unselectedBorder,
        ),
      ),
    );
  }

  Widget _buildModeInstructionCard({
    required String title,
    required String description,
    String? commandToCopy,
    required IconData icon,
    required bool isDark,
  }) {
    final cardBg = isDark
        ? const Color(0xFF232042)
        : AppColors.primarySoft.withValues(alpha: 0.4);
    final cardBorder = isDark
        ? const Color(0xFF3B3568)
        : AppColors.primary.withValues(alpha: 0.15);
    final titleColor = isDark ? const Color(0xFFD1C4E9) : AppColors.primary;
    final descColor = isDark
        ? const Color(0xFFA5A3BE)
        : AppColors.textSecondary;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: titleColor),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: titleColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            description,
            style: TextStyle(fontSize: 11, color: descColor, height: 1.3),
          ),
          if (commandToCopy != null) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xFF0F0E1E),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: isDark ? const Color(0xFF322E58) : Colors.transparent,
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      commandToCopy,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11,
                        color: Color(0xFF90CAF9),
                      ),
                    ),
                  ),
                  InkWell(
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: commandToCopy));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Command copied to clipboard'),
                          duration: Duration(seconds: 2),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    },
                    child: const Icon(
                      Icons.copy_rounded,
                      size: 14,
                      color: Colors.white70,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDiagnosticBadge({
    required String label,
    required bool isPositive,
    required IconData icon,
    required bool isDark,
  }) {
    final bgColor = isPositive
        ? (isDark ? const Color(0xFF143825) : const Color(0xFFDCFCE7))
        : (isDark ? const Color(0xFF381419) : const Color(0xFFFEE2E2));
    final borderColor = isPositive
        ? (isDark ? const Color(0xFF22C55E) : const Color(0xFF86EFAC))
        : (isDark ? const Color(0xFFEF4444) : const Color(0xFFFCA5A5));
    final textColor = isPositive
        ? (isDark ? const Color(0xFF86EFAC) : const Color(0xFF15803D))
        : (isDark ? const Color(0xFFFCA5A5) : const Color(0xFFB91C1C));

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: borderColor, width: 0.8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: textColor),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: textColor,
            ),
          ),
        ],
      ),
    );
  }

  String _formatTime(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    final s = dt.second.toString().padLeft(2, '0');
    return '$h:$m:$s';
  }
}
