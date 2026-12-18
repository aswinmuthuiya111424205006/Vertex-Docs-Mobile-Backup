import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/localization/app_localizations.dart';
import '../../../core/localization/locale_provider.dart';
import '../../../core/search/search_history_service.dart';
import '../../../core/security/biometric_service.dart';
import '../../../core/storage/local_storage_service.dart';
import '../../../core/storage/preference_storage.dart';
import '../../../core/utils/file_utils.dart';
import '../../ai_assistant/providers/ai_assistant_provider.dart';
import '../../auth/providers/auth_provider.dart';
import '../../documents/providers/document_provider.dart';
import '../../legal/widgets/cloud_ai_consent_dialog.dart';
import '../../payments/presentation/screens/payment_history_screen.dart';
import '../../payments/providers/payment_provider.dart';
import '../../subscription/providers/subscription_provider.dart';
import '../../subscription/screens/manage_subscription_screen.dart';
import '../../subscription/screens/upgrade_to_pro_screen.dart';
import '../models/user_profile_model.dart';
import '../services/profile_api_service.dart';
import '../widgets/profile_avatar_widget.dart';
import 'account_security_screen.dart';
import 'active_sessions_screen.dart';
import 'edit_profile_screen.dart';
import 'login_history_screen.dart';
import 'support_center_screen.dart';

class AccountSettingsScreen extends StatefulWidget {
  final bool autoFetch;

  const AccountSettingsScreen({super.key, this.autoFetch = true});

  static Future<void> show(BuildContext context, {bool autoFetch = true}) {
    return Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AccountSettingsScreen(autoFetch: autoFetch),
      ),
    );
  }

  @override
  State<AccountSettingsScreen> createState() => _AccountSettingsScreenState();
}

class _AccountSettingsScreenState extends State<AccountSettingsScreen> {
  final ImagePicker _imagePicker = ImagePicker();

  UserProfileModel? _profile;
  late bool _isLoadingProfile;
  bool _isUploadingAvatar = false;
  bool _isCleaningCache = false;
  bool _isSigningOutAll = false;

  bool _pushNotifications = true;
  bool _emailUpdates = false;
  bool _autoSync = true;
  String _defaultOpenMode = 'in_app_viewer';
  String _defaultStorageMode = 'local_vault';
  int _tempCacheBytes = 0;
  String _appVersion = '1.0.6+8';

  @override
  void initState() {
    super.initState();
    _isLoadingProfile = widget.autoFetch;
    _loadSettingsData();
  }

  Future<void> _loadSettingsData() async {
    final openModeF = PreferenceStorage.getDefaultDocumentOpenMode();
    final storageModeF = PreferenceStorage.getDefaultStorageMode();
    final autoSyncF = PreferenceStorage.getAutoSyncEnabled();
    final pushF = PreferenceStorage.getPushNotificationsEnabled();
    final emailF = PreferenceStorage.getEmailUpdatesEnabled();

    final results = await Future.wait<dynamic>([
      openModeF,
      storageModeF,
      autoSyncF,
      pushF,
      emailF,
    ]);

    if (mounted) {
      setState(() {
        _defaultOpenMode = results[0] as String;
        _defaultStorageMode = results[1] as String;
        _autoSync = results[2] as bool;
        _pushNotifications = results[3] as bool;
        _emailUpdates = results[4] as bool;
      });
    }

    if (!widget.autoFetch) {
      if (mounted && _isLoadingProfile) {
        setState(() => _isLoadingProfile = false);
      }
      return;
    }

    _loadVersion();
    final cacheBytes = await LocalStorageService.calculateTempCacheBytes();
    if (mounted) {
      setState(() => _tempCacheBytes = cacheBytes);
    }
    await _refreshRemoteProfile();
  }

  Future<void> _loadVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (mounted && info.version.isNotEmpty) {
        setState(() => _appVersion = '${info.version}+${info.buildNumber}');
      }
    } catch (_) {}
  }

  Future<void> _refreshRemoteProfile() async {
    try {
      final profile = await ProfileApiService.getProfile();
      if (!mounted) return;
      final prefs = profile.preferences;
      final notifs = prefs['notifications'] is Map
          ? prefs['notifications'] as Map
          : const <String, dynamic>{};

      final push = notifs['push'] is bool
          ? notifs['push'] as bool
          : _pushNotifications;
      final email = notifs['email'] is bool
          ? notifs['email'] as bool
          : _emailUpdates;
      final autoSync = prefs['autoSync'] is bool
          ? prefs['autoSync'] as bool
          : _autoSync;
      final openMode = prefs['defaultDocumentOpenMode']?.toString();
      final storageMode = prefs['defaultStorageMode']?.toString();

      await Future.wait([
        PreferenceStorage.setPushNotificationsEnabled(push),
        PreferenceStorage.setEmailUpdatesEnabled(email),
        PreferenceStorage.setAutoSyncEnabled(autoSync),
        if (openMode != null && openMode.isNotEmpty)
          PreferenceStorage.setDefaultDocumentOpenMode(openMode),
        if (storageMode != null && storageMode.isNotEmpty)
          PreferenceStorage.setDefaultStorageMode(storageMode),
      ]);

      if (!mounted) return;
      setState(() {
        _profile = profile;
        _pushNotifications = push;
        _emailUpdates = email;
        _autoSync = autoSync;
        if (openMode != null && openMode.isNotEmpty)
          _defaultOpenMode = openMode;
        if (storageMode != null && storageMode.isNotEmpty)
          _defaultStorageMode = storageMode;
        _isLoadingProfile = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _isLoadingProfile = false);
      }
    }
  }

  Future<void> _syncPreferencesToServer() async {
    final localeCode = context.read<LocaleProvider>().languageCode;
    final payload = <String, dynamic>{
      'language': localeCode,
      'autoSync': _autoSync,
      'defaultDocumentOpenMode': _defaultOpenMode,
      'defaultStorageMode': _defaultStorageMode,
      'notifications': {'push': _pushNotifications, 'email': _emailUpdates},
    };
    try {
      await ProfileApiService.updateProfile(preferences: payload);
    } catch (_) {
      // Saved locally in PreferenceStorage; remote sync retries on next update
    }
  }

  Future<void> _changeProfilePictureFromSheet() async {
    final user = context.read<AuthProvider>().currentUser;
    final hasPhoto = (_profile?.avatarUrl ?? user?.avatarUrl ?? '').isNotEmpty;

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Change Profile Picture',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: AppColors.text,
                ),
              ),
              const SizedBox(height: 12),
              ListTile(
                leading: _softIcon(Icons.photo_library_rounded),
                title: const Text('Choose from Gallery'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _uploadAvatarFromSource(ImageSource.gallery);
                },
              ),
              ListTile(
                leading: _softIcon(Icons.photo_camera_rounded),
                title: const Text('Take Photo'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _uploadAvatarFromSource(ImageSource.camera);
                },
              ),
              if (hasPhoto)
                ListTile(
                  leading: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: AppColors.errorSoft,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.delete_outline_rounded,
                      color: AppColors.error,
                      size: 20,
                    ),
                  ),
                  title: const Text(
                    'Remove Profile Picture',
                    style: TextStyle(color: AppColors.error),
                  ),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    _removeAvatar();
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _uploadAvatarFromSource(ImageSource source) async {
    try {
      final XFile? picked = await _imagePicker.pickImage(
        source: source,
        maxWidth: 900,
        maxHeight: 900,
        imageQuality: 85,
      );
      if (picked == null || !mounted) return;
      final file = File(picked.path);
      if (await file.length() > 5 * 1024 * 1024) {
        _showSnack('Image exceeds 5 MB maximum upload limit.', isError: true);
        return;
      }

      setState(() => _isUploadingAvatar = true);
      final avatarUrl = await ProfileApiService.uploadAvatarFile(file);
      if (!mounted) return;
      await context.read<AuthProvider>().updateLocalProfile(
        avatarUrl: avatarUrl,
      );
      setState(() {
        _profile = _profile?.copyWith(avatarUrl: avatarUrl);
        _isUploadingAvatar = false;
      });
      _showSnack('Profile picture updated.');
    } catch (e) {
      if (mounted) {
        setState(() => _isUploadingAvatar = false);
        _showSnack(e.toString().replaceAll('Exception: ', ''), isError: true);
      }
    }
  }

  Future<void> _removeAvatar() async {
    setState(() => _isUploadingAvatar = true);
    try {
      final updated = await ProfileApiService.updateProfile(clearAvatar: true);
      if (!mounted) return;
      await context.read<AuthProvider>().updateLocalProfile(
        clearAvatarUrl: true,
      );
      setState(() {
        _profile = _profile?.copyWith(clearAvatar: true) ?? updated;
        _isUploadingAvatar = false;
      });
      _showSnack('Profile picture removed.');
    } catch (e) {
      if (mounted) {
        setState(() => _isUploadingAvatar = false);
        _showSnack(e.toString().replaceAll('Exception: ', ''), isError: true);
      }
    }
  }

  void _showLanguageSheet(LocaleProvider localeProvider) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'App Language',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: AppColors.text,
                ),
              ),
              const SizedBox(height: 10),
              ...const [
                (
                  code: 'en',
                  nativeName: 'English',
                  englishName: 'English',
                  flag: '🇺🇸',
                ),
                (
                  code: 'ta',
                  nativeName: 'தமிழ் (Tamil)',
                  englishName: 'Tamil',
                  flag: '🇮🇳',
                ),
                (
                  code: 'hi',
                  nativeName: 'हिन्दी (Hindi)',
                  englishName: 'Hindi',
                  flag: '🇮🇳',
                ),
              ].map((opt) {
                final selected = localeProvider.languageCode == opt.code;
                return ListTile(
                  leading: Text(opt.flag, style: const TextStyle(fontSize: 22)),
                  title: Text(opt.nativeName),
                  subtitle: Text(opt.englishName),
                  trailing: selected
                      ? const Icon(
                          Icons.check_circle_rounded,
                          color: AppColors.primary,
                        )
                      : null,
                  onTap: () async {
                    Navigator.of(ctx).pop();
                    await localeProvider.setLanguageCode(opt.code);
                    await _syncPreferencesToServer();
                  },
                );
              }),
            ],
          ),
        ),
      ),
    );
  }

  void _showDefaultOpenModeSheet() {
    const options = [
      (
        id: 'in_app_viewer',
        title: 'Vertex Built-In Viewer',
        subtitle: 'Open PDFs in Full-Screen Viewer and Office docs in-app',
        icon: Icons.menu_book_rounded,
      ),
      (
        id: 'reading_mode',
        title: 'Reading Mode',
        subtitle: 'Open documents in clean distraction-free reading layout',
        icon: Icons.chrome_reader_mode_rounded,
      ),
      (
        id: 'external_app',
        title: 'External Default App',
        subtitle: 'Launch files with installed Android document apps',
        icon: Icons.open_in_new_rounded,
      ),
    ];

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Default Document Opening',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: AppColors.text,
                ),
              ),
              const SizedBox(height: 10),
              ...options.map((opt) {
                final selected = _defaultOpenMode == opt.id;
                return ListTile(
                  leading: _softIcon(opt.icon),
                  title: Text(opt.title),
                  subtitle: Text(opt.subtitle),
                  trailing: selected
                      ? const Icon(
                          Icons.check_circle_rounded,
                          color: AppColors.primary,
                        )
                      : null,
                  onTap: () async {
                    Navigator.of(ctx).pop();
                    await PreferenceStorage.setDefaultDocumentOpenMode(opt.id);
                    if (mounted) setState(() => _defaultOpenMode = opt.id);
                    await _syncPreferencesToServer();
                  },
                );
              }),
            ],
          ),
        ),
      ),
    );
  }

  void _showStoragePreferenceSheet() {
    const options = [
      (
        id: 'local_vault',
        title: 'Local Vault (On-Device)',
        subtitle: 'Save documents locally first with full offline access',
        icon: Icons.smartphone_rounded,
      ),
      (
        id: 'cloud_vault',
        title: 'Cloud Vault (Encrypted Sync)',
        subtitle: 'Sync to private cloud storage when Pro access is active',
        icon: Icons.cloud_done_outlined,
      ),
      (
        id: 'ask',
        title: 'Ask Before Saving',
        subtitle: 'Prompt whether to keep copies strictly local or sync',
        icon: Icons.tune_rounded,
      ),
    ];

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Default Storage Preference',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: AppColors.text,
                ),
              ),
              const SizedBox(height: 10),
              ...options.map((opt) {
                final selected = _defaultStorageMode == opt.id;
                return ListTile(
                  leading: _softIcon(opt.icon),
                  title: Text(opt.title),
                  subtitle: Text(opt.subtitle),
                  trailing: selected
                      ? const Icon(
                          Icons.check_circle_rounded,
                          color: AppColors.primary,
                        )
                      : null,
                  onTap: () async {
                    Navigator.of(ctx).pop();
                    await PreferenceStorage.setDefaultStorageMode(opt.id);
                    if (mounted) setState(() => _defaultStorageMode = opt.id);
                    await _syncPreferencesToServer();
                  },
                );
              }),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showTwoFactorSheet() async {
    final biometricEnabled = await BiometricService.isBiometricLockEnabled();
    final biometricLabel = await BiometricService.getBiometricLabel();
    if (!mounted) return;

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Two-Factor & Device Protection',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: AppColors.text,
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.surfaceMuted,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.phonelink_lock_rounded,
                          color: AppColors.primary,
                        ),
                        const SizedBox(width: 10),
                        const Expanded(
                          child: Text(
                            'Authenticator App (TOTP) 2FA',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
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
                          child: const Text(
                            'NOT ENABLED',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: AppColors.primary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'TOTP two-factor enrollment is not yet available on the authentication server. Your account is protected by verified Email OTP recovery and device-level Biometric Lock.',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: AppColors.textSecondary,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: _softIcon(Icons.fingerprint_rounded),
                title: Text(biometricLabel),
                subtitle: Text(
                  biometricEnabled
                      ? 'Active on this device'
                      : 'Not configured on this device',
                ),
                trailing: TextButton(
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    AccountSecurityScreen.show(context);
                  },
                  child: const Text('Configure'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showPrivacySettingsSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Consumer<AuthProvider>(
        builder: (context, auth, _) {
          final user = auth.currentUser;
          final cloudAiConsent = user?.cloudAiConsent ?? false;
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Privacy Settings',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: AppColors.text,
                    ),
                  ),
                  const SizedBox(height: 10),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    value: cloudAiConsent,
                    activeTrackColor: AppColors.primary,
                    title: const Text('Cloud AI Processing Consent'),
                    subtitle: Text(
                      cloudAiConsent
                          ? 'Enabled (Google Gemini & OpenAI)'
                          : 'Disabled (Tap to enable Cloud AI processing)',
                    ),
                    onChanged: (val) async {
                      if (val) {
                        final approved = await CloudAiConsentDialog.show(
                          context,
                        );
                        if (approved != true) return;
                        final ok = await auth.updateCloudAiConsent(true);
                        if (!mounted) return;
                        if (ok) {
                          _showSnack('Cloud AI processing enabled.');
                        } else {
                          _showSnack(
                            auth.errorMessage ?? 'Could not update consent.',
                            isError: true,
                          );
                        }
                      } else {
                        final confirmed = await showDialog<bool>(
                          context: context,
                          builder: (dialogCtx) => AlertDialog(
                            title: const Text('Withdraw Cloud AI Consent'),
                            content: const Text(
                              'Withdrawing Cloud AI consent stops all future transmission of document content to Cloud AI providers. Local on-device tools will continue to work.',
                            ),
                            actions: [
                              TextButton(
                                onPressed: () =>
                                    Navigator.of(dialogCtx).pop(false),
                                child: const Text('Keep Enabled'),
                              ),
                              ElevatedButton(
                                onPressed: () =>
                                    Navigator.of(dialogCtx).pop(true),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppColors.error,
                                  foregroundColor: Colors.white,
                                ),
                                child: const Text('Disable Cloud AI'),
                              ),
                            ],
                          ),
                        );
                        if (confirmed != true) return;
                        final ok = await auth.updateCloudAiConsent(false);
                        if (!mounted) return;
                        if (ok) {
                          _showSnack(
                            'Cloud AI processing disabled. Future requests will not send data to Cloud AI.',
                          );
                        } else {
                          _showSnack(
                            auth.errorMessage ?? 'Could not update consent.',
                            isError: true,
                          );
                        }
                      }
                    },
                  ),
                  const Divider(),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: _softIcon(Icons.history_toggle_off_rounded),
                    title: const Text('Clear Local Search History'),
                    subtitle: const Text(
                      'Remove saved document and tool search queries on this device',
                    ),
                    onTap: () async {
                      final uid = user?.id;
                      await SearchHistoryService.clearSearchHistory(
                        SearchHistoryDomain.documents,
                        userId: uid,
                      );
                      await SearchHistoryService.clearSearchHistory(
                        SearchHistoryDomain.tools,
                      );
                      if (ctx.mounted) Navigator.of(ctx).pop();
                      if (mounted) _showSnack('Local search history cleared.');
                    },
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: _softIcon(Icons.privacy_tip_outlined),
                    title: const Text('Review Privacy Policy'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () {
                      Navigator.of(ctx).pop();
                      Navigator.of(this.context).pushNamed('/legal/privacy');
                    },
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _showConnectedAccountsSheet() {
    final user = context.read<AuthProvider>().currentUser;
    final provider = (_profile?.authProvider ?? user?.authProvider ?? 'EMAIL')
        .toUpperCase();
    final hasPassword = _profile?.hasPassword ?? user?.hasPassword ?? true;
    final googleLinked = _profile?.googleLinked ?? user?.googleLinked ?? false;

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Connected Sign-In Methods',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: AppColors.text,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Primary auth provider: $provider',
                style: const TextStyle(
                  fontSize: 12.5,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 12),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: _softIcon(Icons.password_rounded),
                title: const Text('Email & Password'),
                subtitle: Text(user?.email ?? ''),
                trailing: _statusTag(
                  hasPassword ? 'Connected' : 'Not Set',
                  hasPassword,
                ),
              ),
              const Divider(height: 1),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: _softIcon(Icons.g_mobiledata_rounded),
                title: const Text('Google Sign-In'),
                subtitle: Text(
                  googleLinked
                      ? 'Linked for one-tap authentication'
                      : 'Sign in with Google using the same email to link',
                ),
                trailing: _statusTag(
                  googleLinked ? 'Linked' : 'Not Linked',
                  googleLinked,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _confirmCleanupCache() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Clear Temporary Cache?'),
        content: Text(
          'This removes temporary preview and conversion files (${FileUtils.formatBytes(_tempCacheBytes)}).\n\nYour Local Vault and Cloud Vault documents will NOT be deleted.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(context.l10n.cancel),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Clear Cache'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;
    setState(() => _isCleaningCache = true);

    final result = await LocalStorageService.clearTempCache();
    final updatedBytes = await LocalStorageService.calculateTempCacheBytes();

    if (!mounted) return;
    setState(() {
      _tempCacheBytes = updatedBytes;
      _isCleaningCache = false;
    });
    _showSnack(
      result.filesRemoved > 0
          ? 'Cleared ${result.filesRemoved} temp file(s) (${FileUtils.formatBytes(result.bytesFreed)}).'
          : 'Temporary cache is already clean.',
    );
  }

  Future<void> _performSignOutAllDevices() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Row(
          children: [
            Icon(Icons.power_settings_new_rounded, color: AppColors.error),
            SizedBox(width: 10),
            Expanded(child: Text('Sign Out From All Devices?')),
          ],
        ),
        content: const Text(
          'This will immediately revoke authentication tokens across every phone, tablet, and browser signed into your account.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(context.l10n.cancel),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Sign Out All'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;
    setState(() => _isSigningOutAll = true);

    try {
      final docProvider = context.read<DocumentProvider>();
      final subProvider = context.read<SubscriptionProvider>();
      final aiProvider = context.read<AiAssistantProvider>();
      final paymentProvider = context.read<PaymentProvider>();
      final authProvider = context.read<AuthProvider>();

      await ProfileApiService.logoutAll();
      await authProvider.logout();

      docProvider.clear();
      subProvider.clear();
      aiProvider.clear();
      paymentProvider.clear();

      if (mounted) {
        Navigator.of(context).pushNamedAndRemoveUntil('/login', (_) => false);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSigningOutAll = false);
        _showSnack(e.toString().replaceAll('Exception: ', ''), isError: true);
      }
    }
  }

  void _confirmSingleSignOut() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            const Icon(Icons.logout_rounded, color: AppColors.error),
            const SizedBox(width: 10),
            Text(context.l10n.signOutConfirmTitle),
          ],
        ),
        content: Text(context.l10n.signOutConfirmMessage),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(context.l10n.cancel),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () async {
              Navigator.of(ctx).pop();
              final docProvider = context.read<DocumentProvider>();
              final subProvider = context.read<SubscriptionProvider>();
              final aiProvider = context.read<AiAssistantProvider>();
              final paymentProvider = context.read<PaymentProvider>();

              await context.read<AuthProvider>().logout();

              docProvider.clear();
              subProvider.clear();
              aiProvider.clear();
              paymentProvider.clear();

              if (mounted) {
                Navigator.of(context)
                    .pushNamedAndRemoveUntil('/login', (_) => false);
              }
            },
            child: Text(context.l10n.signOut),
          ),
        ],
      ),
    );
  }

  void _showSnack(String message, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? AppColors.error : AppColors.success,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Widget _softIcon(IconData icon, {Color color = AppColors.primary}) {
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(11),
      ),
      child: Icon(icon, color: color, size: 20),
    );
  }

  Widget _statusTag(String label, bool active) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: active ? AppColors.primarySoft : AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: active ? AppColors.primary : AppColors.textSecondary,
        ),
      ),
    );
  }

  String _openModeLabel(String mode) {
    switch (mode) {
      case 'reading_mode':
        return 'Reading Mode';
      case 'external_app':
        return 'External App';
      default:
        return 'Built-In Viewer';
    }
  }

  String _storageModeLabel(String mode) {
    switch (mode) {
      case 'cloud_vault':
        return 'Cloud Vault';
      case 'ask':
        return 'Ask Every Time';
      default:
        return 'Local Vault';
    }
  }

  @override
  Widget build(BuildContext context) {
    final authProvider = context.watch<AuthProvider>();
    final docProvider = context.watch<DocumentProvider>();
    final subProvider = context.watch<SubscriptionProvider>();
    final localeProvider = context.watch<LocaleProvider>();

    final user = authProvider.currentUser;
    final fullName = _profile?.fullName ?? user?.displayName ?? 'Vertex User';
    final email = _profile?.email ?? user?.email ?? '';
    final phone = _profile?.phoneNumber ?? user?.phoneNumber;
    final avatarUrl = _profile?.avatarUrl ?? user?.avatarUrl;
    final createdAt = _profile?.createdAt ?? user?.createdAt;

    final subInfo = subProvider.subscriptionInfo;
    final isPro =
        subProvider.hasActivePro ||
        (_profile?.isProAccount ?? false) ||
        (user?.isSubscriptionActive == true || user?.hasCloudAccess == true);
    final planName = (subInfo != null && subInfo.subscriptionPlan.isNotEmpty)
        ? subInfo.subscriptionPlan
        : (_profile?.storagePlan ??
              user?.storagePlan ??
              (isPro ? 'PRO' : 'FREE'));
    final subStatus =
        subInfo?.subscriptionStatus ??
        _profile?.subscriptionStatus ??
        user?.subscriptionStatus ??
        'FREE';
    final expiresAt =
        (subInfo?.subscriptionEndDate != null
            ? DateTime.tryParse(subInfo!.subscriptionEndDate!)
            : null) ??
        _profile?.subscriptionExpiresAt ??
        user?.subscriptionExpiresAt;

    final localUsed = docProvider.actualVaultUsageBytes;
    final localQuota = docProvider.localVaultQuotaBytes;
    final localRemaining = docProvider.localVaultRemainingBytes;
    final localDocs = docProvider.localDocumentCount;

    final cloudQuota =
        _profile?.storageQuotaBytes ??
        (docProvider.cloudVaultQuotaBytes > 0
            ? docProvider.cloudVaultQuotaBytes
            : (user?.storageQuotaBytes ?? 104857600));
    final cloudUsed =
        _profile?.storageUsedBytes ??
        (docProvider.cloudVaultUsedBytes > 0
            ? docProvider.cloudVaultUsedBytes
            : (user?.storageUsedBytes ?? 0));
    final cloudRemaining = (cloudQuota - cloudUsed).clamp(
      0,
      cloudQuota > 0 ? cloudQuota : 0,
    );
    final cloudDocs = docProvider.cloudDocumentCount > 0
        ? docProvider.cloudDocumentCount
        : (_profile?.documentCount ?? 0);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.text,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, color: AppColors.border),
        ),
        title: Text(
          context.l10n.accountSettings,
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
        ),
        actions: [
          if (_isLoadingProfile)
            const Padding(
              padding: EdgeInsets.only(right: 16),
              child: Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppColors.primary,
                  ),
                ),
              ),
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _loadSettingsData,
        color: AppColors.primary,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 36),
          children: [
            // A. PROFILE INFORMATION CARD
            _buildProfileHeroCard(
              fullName: fullName,
              email: email,
              phone: phone,
              avatarUrl: avatarUrl,
              isPro: isPro,
              createdAt: createdAt,
            ),
            const SizedBox(height: 22),

            // B. ACCOUNT PREFERENCES (Zero theme controls)
            _buildSectionHeader('Account Preferences'),
            _buildCardGroup([
              _buildSettingsTile(
                key: const ValueKey('account_settings_language_tile'),
                icon: Icons.language_rounded,
                title: context.l10n.appLanguage,
                subtitle: localeProvider.currentLanguageName,
                onTap: () => _showLanguageSheet(localeProvider),
              ),
              _buildDivider(),
              SwitchListTile.adaptive(
                key: const ValueKey('account_settings_push_notif_switch'),
                secondary: _softIcon(Icons.notifications_active_outlined),
                activeTrackColor: AppColors.primary,
                title: const Text(
                  'Push Notifications',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.text,
                  ),
                ),
                subtitle: const Text(
                  'Signature requests, sync alerts, and account updates',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
                value: _pushNotifications,
                onChanged: (val) async {
                  setState(() => _pushNotifications = val);
                  await PreferenceStorage.setPushNotificationsEnabled(val);
                  await _syncPreferencesToServer();
                },
              ),
              _buildDivider(),
              SwitchListTile.adaptive(
                key: const ValueKey('account_settings_email_notif_switch'),
                secondary: _softIcon(Icons.mark_email_read_outlined),
                activeTrackColor: AppColors.primary,
                title: const Text(
                  'Email Notifications',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.text,
                  ),
                ),
                subtitle: const Text(
                  'Security alerts and billing receipts via email',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
                value: _emailUpdates,
                onChanged: (val) async {
                  setState(() => _emailUpdates = val);
                  await PreferenceStorage.setEmailUpdatesEnabled(val);
                  await _syncPreferencesToServer();
                },
              ),
              _buildDivider(),
              _buildSettingsTile(
                key: const ValueKey('account_settings_open_mode_tile'),
                icon: Icons.description_outlined,
                title: 'Default Document Opening',
                subtitle: _openModeLabel(_defaultOpenMode),
                onTap: _showDefaultOpenModeSheet,
              ),
              _buildDivider(),
              _buildSettingsTile(
                key: const ValueKey('account_settings_storage_pref_tile'),
                icon: Icons.folder_special_outlined,
                title: 'Storage Preference',
                subtitle: _storageModeLabel(_defaultStorageMode),
                onTap: _showStoragePreferenceSheet,
              ),
              _buildDivider(),
              SwitchListTile.adaptive(
                key: const ValueKey('account_settings_auto_sync_switch'),
                secondary: _softIcon(Icons.cloud_sync_outlined),
                activeTrackColor: AppColors.primary,
                title: const Text(
                  'Automatic Cloud Sync',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.text,
                  ),
                ),
                subtitle: Text(
                  isPro ? 'Automatically sync supported documents when online' : 'Active for Pro Cloud Vault accounts (Local Vault works offline)',
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
                value: _autoSync,
                onChanged: (val) async {
                  setState(() => _autoSync = val);
                  await PreferenceStorage.setAutoSyncEnabled(val);
                  await _syncPreferencesToServer();
                },
              ),
            ]),
            const SizedBox(height: 22),

            // C. SECURITY & PRIVACY
            _buildSectionHeader('Security & Privacy'),
            _buildCardGroup([
              _buildSettingsTile(
                key: const ValueKey('account_settings_change_password_tile'),
                icon: Icons.lock_reset_rounded,
                title: 'Change Password',
                subtitle: (_profile?.hasPassword ?? user?.hasPassword ?? true)
                    ? 'Update password & biometric device lock'
                    : 'Signed in via Google; manage security options',
                onTap: () => AccountSecurityScreen.show(context),
              ),
              _buildDivider(),
              _buildSettingsTile(
                key: const ValueKey('account_settings_sessions_tile'),
                icon: Icons.devices_rounded,
                title: 'Active Devices & Sessions',
                subtitle: 'Inspect logged-in devices and revoke tokens',
                onTap: () => ActiveSessionsScreen.show(context),
              ),
              _buildDivider(),
              _buildSettingsTile(
                key: const ValueKey('account_settings_login_history_tile'),
                icon: Icons.history_rounded,
                title: 'Login History',
                subtitle: 'Recent sign-in events, devices & timestamps',
                onTap: () => LoginHistoryScreen.show(context),
              ),
              _buildDivider(),
              _buildSettingsTile(
                key: const ValueKey('account_settings_two_factor_tile'),
                icon: Icons.phonelink_lock_rounded,
                title: 'Two-Factor Authentication',
                subtitle: 'View server 2FA availability & Biometric Lock',
                onTap: _showTwoFactorSheet,
              ),
              _buildDivider(),
              _buildSettingsTile(
                key: const ValueKey('account_settings_privacy_tile'),
                icon: Icons.shield_outlined,
                title: 'Privacy Settings',
                subtitle: 'Cloud AI consent, search history & data controls',
                onTap: _showPrivacySettingsSheet,
              ),
              _buildDivider(),
              _buildSettingsTile(
                key: const ValueKey('account_settings_connected_accounts_tile'),
                icon: Icons.link_rounded,
                title: 'Manage Connected Accounts',
                subtitle: 'Email/Password and Google authentication status',
                onTap: _showConnectedAccountsSheet,
              ),
              _buildDivider(),
              _buildSettingsTile(
                key: const ValueKey('account_settings_logout_all_tile'),
                icon: Icons.power_settings_new_rounded,
                iconColor: AppColors.error,
                titleColor: AppColors.error,
                title: 'Sign Out From All Devices',
                subtitle: _isSigningOutAll
                    ? 'Revoking all active sessions...'
                    : 'Immediately invalidate all active device tokens',
                onTap: _isSigningOutAll ? () {} : _performSignOutAllDevices,
              ),
            ]),
            const SizedBox(height: 22),

            // D. SUBSCRIPTION & BILLING
            _buildSectionHeader('Subscription & Billing'),
            _buildSubscriptionCard(
              isPro: isPro,
              planName: planName,
              status: subStatus,
              expiresAt: expiresAt,
              cloudUsed: cloudUsed,
              cloudQuota: cloudQuota,
            ),
            const SizedBox(height: 22),

            // E. STORAGE MANAGEMENT
            _buildSectionHeader('Storage Management'),
            _buildStorageManagementCard(
              localUsed: localUsed,
              localQuota: localQuota,
              localRemaining: localRemaining,
              localDocs: localDocs,
              cloudUsed: cloudUsed,
              cloudQuota: cloudQuota,
              cloudRemaining: cloudRemaining,
              cloudDocs: cloudDocs,
              isPro: isPro,
            ),
            const SizedBox(height: 22),

            // F. SUPPORT & ABOUT
            _buildSectionHeader('Support & About'),
            _buildCardGroup([
              _buildSettingsTile(
                icon: Icons.help_center_outlined,
                title: 'Help Center',
                subtitle: 'FAQs, offline vault guide & tools help',
                onTap: () => SupportCenterScreen.show(context, initialTab: 0),
              ),
              _buildDivider(),
              _buildSettingsTile(
                icon: Icons.support_agent_rounded,
                title: 'Contact Support',
                subtitle: 'Reach JM Vertex Docs support team',
                onTap: () => SupportCenterScreen.show(context, initialTab: 1),
              ),
              _buildDivider(),
              _buildSettingsTile(
                icon: Icons.bug_report_outlined,
                title: 'Report a Problem',
                subtitle: 'Submit bug reports & view ticket status',
                onTap: () => SupportCenterScreen.show(context, initialTab: 1),
              ),
              _buildDivider(),
              _buildSettingsTile(
                icon: Icons.privacy_tip_outlined,
                title: 'Privacy Policy',
                subtitle: 'How your documents and data are handled',
                onTap: () => Navigator.of(context).pushNamed('/legal/privacy'),
              ),
              _buildDivider(),
              _buildSettingsTile(
                icon: Icons.gavel_rounded,
                title: 'Terms and Conditions',
                subtitle: 'Service terms & acceptable use',
                onTap: () => Navigator.of(context).pushNamed('/legal/terms'),
              ),
              _buildDivider(),
              _buildSettingsTile(
                icon: Icons.info_outline_rounded,
                title: 'About Vertex Docs',
                subtitle: 'App Version $_appVersion',
                onTap: () => SupportCenterScreen.show(context, initialTab: 2),
              ),
            ]),
            const SizedBox(height: 22),

            // G. SIGN OUT
            _buildSectionHeader('Account Session'),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ElevatedButton.icon(
                    key: const ValueKey('account_settings_sign_out_btn'),
                    onPressed: _confirmSingleSignOut,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.error,
                      foregroundColor: Colors.white,
                    ),
                    icon: const Icon(Icons.logout_rounded, size: 18),
                    label: Text(context.l10n.signOut),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _isSigningOutAll
                        ? null
                        : _performSignOutAllDevices,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.error,
                      side: BorderSide(
                        color: AppColors.error.withValues(alpha: 0.4),
                      ),
                    ),
                    icon: const Icon(Icons.devices_other_rounded, size: 18),
                    label: const Text('Sign Out From All Devices'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildProfileHeroCard({
    required String fullName,
    required String email,
    required String? phone,
    required String? avatarUrl,
    required bool isPro,
    required DateTime? createdAt,
  }) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.border),
        boxShadow: AppColors.subtleShadow,
      ),
      child: Column(
        children: [
          Row(
            children: [
              Stack(
                alignment: Alignment.center,
                children: [
                  ProfileAvatarWidget(
                    avatarUrl: avatarUrl,
                    displayName: fullName,
                    email: email,
                    size: 74,
                    onEditTap: _isUploadingAvatar
                        ? null
                        : _changeProfilePictureFromSheet,
                  ),
                  if (_isUploadingAvatar)
                    Container(
                      width: 74,
                      height: 74,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white.withValues(alpha: 0.78),
                      ),
                      child: const Center(
                        child: SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            fullName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: AppColors.text,
                              letterSpacing: -0.3,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: isPro
                                ? const Color(0xFFFEF3C7)
                                : AppColors.primarySoft,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            isPro ? 'PRO' : 'FREE',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              color: isPro
                                  ? const Color(0xFFB45309)
                                  : AppColors.primary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      email,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        const Icon(
                          Icons.phone_outlined,
                          size: 13.5,
                          color: AppColors.textMuted,
                        ),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            phone != null && phone.isNotEmpty
                                ? phone
                                : 'Add phone number',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: phone != null && phone.isNotEmpty
                                  ? AppColors.text
                                  : AppColors.textMuted,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (createdAt != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Member since ${DateFormat('MMM d, yyyy').format(createdAt.toLocal())}',
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _isUploadingAvatar
                      ? null
                      : _changeProfilePictureFromSheet,
                  icon: const Icon(Icons.photo_camera_outlined, size: 17),
                  label: const Text('Change Photo'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton.icon(
                  key: const ValueKey('account_settings_edit_profile_btn'),
                  onPressed: () async {
                    final changed = await EditProfileScreen.show(context);
                    if (changed == true && mounted) {
                      await _refreshRemoteProfile();
                    }
                  },
                  icon: const Icon(Icons.edit_outlined, size: 17),
                  label: const Text('Edit Profile'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSubscriptionCard({
    required bool isPro,
    required String planName,
    required String status,
    required DateTime? expiresAt,
    required int cloudUsed,
    required int cloudQuota,
  }) {
    final quotaRatio = cloudQuota > 0
        ? (cloudUsed / cloudQuota).clamp(0.0, 1.0)
        : 0.0;

    return Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: AppColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _softIcon(
                  Icons.workspace_premium_rounded,
                  color: isPro ? const Color(0xFFD97706) : AppColors.primary,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        planName,
                        style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                          color: AppColors.text,
                        ),
                      ),
                      Text(
                        expiresAt != null
                            ? 'Status: $status • Renews ${DateFormat('MMM d, y').format(expiresAt.toLocal())}'
                            : 'Status: $status',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                _statusTag(isPro ? 'ACTIVE' : 'FREE', isPro),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Cloud Plan Quota',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: AppColors.textSecondary,
                  ),
                ),
                Text(
                  '${FileUtils.formatBytes(cloudUsed)} / ${FileUtils.formatBytes(cloudQuota)}',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.text,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: quotaRatio,
                minHeight: 7,
                backgroundColor: AppColors.primarySoft,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(height: 12),
            const Divider(height: 1),
            if (!isPro)
              _buildSettingsTile(
                key: const ValueKey('account_settings_upgrade_tile'),
                icon: Icons.rocket_launch_outlined,
                title: 'Upgrade to Pro',
                subtitle: 'Unlock encrypted Cloud Vault sync & expanded quota',
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const UpgradeToProScreen()),
                ),
              ),
            if (!isPro) _buildDivider(),
            _buildSettingsTile(
              key: const ValueKey('account_settings_manage_sub_tile'),
              icon: Icons.tune_rounded,
              title: 'Manage Subscription',
              subtitle: 'Compare plans, renewal details & cancellation',
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const ManageSubscriptionScreen(),
                ),
              ),
            ),
            _buildDivider(),
            _buildSettingsTile(
              key: const ValueKey('account_settings_payment_history_tile'),
              icon: Icons.receipt_long_outlined,
              title: 'Payment History & Receipts',
              subtitle: 'View Razorpay invoices & transaction receipts',
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const PaymentHistoryScreen()),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStorageManagementCard({
    required int localUsed,
    required int localQuota,
    required int localRemaining,
    required int localDocs,
    required int cloudUsed,
    required int cloudQuota,
    required int cloudRemaining,
    required int cloudDocs,
    required bool isPro,
  }) {
    final localRatio = localQuota > 0
        ? (localUsed / localQuota).clamp(0.0, 1.0)
        : 0.0;
    final cloudRatio = cloudQuota > 0
        ? (cloudUsed / cloudQuota).clamp(0.0, 1.0)
        : 0.0;

    return Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: AppColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Local Vault Storage (clearly separate)
            _buildVaultMeter(
              icon: Icons.smartphone_rounded,
              title: 'Local Vault (On-Device)',
              usedText: FileUtils.formatBytes(localUsed),
              totalText: FileUtils.formatBytes(localQuota),
              availableText:
                  '${FileUtils.formatBytes(localRemaining)} available',
              docCountLabel: '$localDocs local file(s)',
              progress: localRatio,
            ),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 14),
              child: Divider(height: 1),
            ),
            // Cloud Vault Storage (clearly separate)
            _buildVaultMeter(
              icon: Icons.cloud_outlined,
              title: 'Cloud Vault (Server Sync)',
              usedText: FileUtils.formatBytes(cloudUsed),
              totalText: FileUtils.formatBytes(cloudQuota),
              availableText: isPro
                  ? '${FileUtils.formatBytes(cloudRemaining)} available'
                  : 'Upgrade to Pro for Cloud Vault uploads',
              docCountLabel: '$cloudDocs cloud doc(s)',
              progress: cloudRatio,
            ),
            const SizedBox(height: 14),
            const Divider(height: 1),
            _buildSettingsTile(
              key: const ValueKey('account_settings_cleanup_tile'),
              icon: Icons.cleaning_services_outlined,
              title: 'Clear Temporary Cache',
              subtitle: _isCleaningCache
                  ? 'Cleaning temporary files...'
                  : 'Temp files: ${FileUtils.formatBytes(_tempCacheBytes)} (vault documents are preserved)',
              onTap: _isCleaningCache ? () {} : _confirmCleanupCache,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildVaultMeter({
    required IconData icon,
    required String title,
    required String usedText,
    required String totalText,
    required String availableText,
    required String docCountLabel,
    required double progress,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _softIcon(icon),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.text,
                    ),
                  ),
                  Text(
                    '$docCountLabel • $availableText',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            Text(
              '$usedText / $totalText',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: AppColors.primary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: progress,
            minHeight: 7,
            backgroundColor: AppColors.primarySoft,
            color: AppColors.primary,
          ),
        ),
      ],
    );
  }

  Widget _buildSectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        title.toUpperCase(),
        style: const TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w800,
          color: AppColors.textSecondary,
          letterSpacing: 0.9,
        ),
      ),
    );
  }

  Widget _buildCardGroup(List<Widget> children) {
    return Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: AppColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(children: children),
    );
  }

  Widget _buildDivider() => const Divider(height: 1, indent: 64);

  Widget _buildSettingsTile({
    Key? key,
    required IconData icon,
    Color iconColor = AppColors.primary,
    Color? titleColor,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return ListTile(
      key: key,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
      leading: _softIcon(icon, color: iconColor),
      title: Text(
        title,
        style: TextStyle(
          fontSize: 14.5,
          fontWeight: FontWeight.w600,
          color: titleColor ?? AppColors.text,
        ),
      ),
      subtitle: Text(
        subtitle,
        style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
      ),
      trailing: const Icon(
        Icons.chevron_right_rounded,
        color: AppColors.textMuted,
      ),
      onTap: onTap,
    );
  }
}
