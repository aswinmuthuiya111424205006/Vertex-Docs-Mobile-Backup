import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/localization/app_localizations.dart';
import '../../auth/providers/auth_provider.dart';
import '../models/user_profile_model.dart';
import '../services/profile_api_service.dart';
import '../widgets/profile_avatar_widget.dart';

class EditProfileScreen extends StatefulWidget {
  final bool autoFetch;

  const EditProfileScreen({super.key, this.autoFetch = true});

  static Future<bool?> show(BuildContext context, {bool autoFetch = true}) {
    return Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => EditProfileScreen(autoFetch: autoFetch),
      ),
    );
  }

  @override
  State<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends State<EditProfileScreen> {
  static final RegExp _phoneRegex = RegExp(r'^\+?[0-9\-\s()]{7,20}$');

  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _imagePicker = ImagePicker();

  UserProfileModel? _profile;
  File? _pendingAvatarFile;
  bool _removeAvatarRequested = false;
  bool _isLoading = true;
  bool _isSaving = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadInitialData();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  Future<void> _loadInitialData() async {
    final user = context.read<AuthProvider>().currentUser;
    _nameController.text = user?.fullName ?? '';
    _phoneController.text = user?.phoneNumber ?? '';

    if (!widget.autoFetch) {
      _isLoading = false;
      return;
    }

    try {
      final profile = await ProfileApiService.getProfile();
      if (!mounted) return;
      setState(() {
        _profile = profile;
        if (profile.fullName != null) {
          _nameController.text = profile.fullName!;
        }
        if (profile.phoneNumber != null) {
          _phoneController.text = profile.phoneNumber!;
        }
        _isLoading = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _pickAvatar(ImageSource source) async {
    try {
      final XFile? picked = await _imagePicker.pickImage(
        source: source,
        maxWidth: 900,
        maxHeight: 900,
        imageQuality: 85,
      );
      if (picked == null || !mounted) return;
      final file = File(picked.path);
      final bytes = await file.length();
      if (bytes > 5 * 1024 * 1024) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Please choose an image smaller than 5 MB.'),
              backgroundColor: AppColors.error,
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
        return;
      }
      setState(() {
        _pendingAvatarFile = file;
        _removeAvatarRequested = false;
        _errorMessage = null;
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not access image: $e'),
            backgroundColor: AppColors.error,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  void _showPhotoPickerSheet() {
    final hasExistingPhoto =
        !_removeAvatarRequested &&
        (_pendingAvatarFile != null ||
            (_profile?.avatarUrl ??
                    context.read<AuthProvider>().currentUser?.avatarUrl ??
                    '')
                .isNotEmpty);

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
                'Update Profile Photo',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: AppColors.text,
                ),
              ),
              const SizedBox(height: 12),
              ListTile(
                leading: _sheetIcon(Icons.photo_library_rounded),
                title: const Text('Choose from Gallery'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _pickAvatar(ImageSource.gallery);
                },
              ),
              ListTile(
                leading: _sheetIcon(Icons.photo_camera_rounded),
                title: const Text('Take Photo'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _pickAvatar(ImageSource.camera);
                },
              ),
              if (hasExistingPhoto)
                ListTile(
                  leading: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: AppColors.error.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.delete_outline_rounded,
                      color: AppColors.error,
                      size: 20,
                    ),
                  ),
                  title: const Text(
                    'Remove Current Photo',
                    style: TextStyle(color: AppColors.error),
                  ),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    setState(() {
                      _pendingAvatarFile = null;
                      _removeAvatarRequested = true;
                    });
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sheetIcon(IconData icon) {
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: AppColors.primarySoft,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(icon, color: AppColors.primary, size: 20),
    );
  }

  Future<void> _saveChanges() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() {
      _isSaving = true;
      _errorMessage = null;
    });

    try {
      final authProvider = context.read<AuthProvider>();
      final trimmedName = _nameController.text.trim();
      final trimmedPhone = _phoneController.text.trim();

      String? uploadedAvatarUrl;
      if (_pendingAvatarFile != null) {
        uploadedAvatarUrl = await ProfileApiService.uploadAvatarFile(
          _pendingAvatarFile!,
        );
      }

      final preservedPrefs = Map<String, dynamic>.from(
        _profile?.preferences ?? const <String, dynamic>{},
      )..remove('theme');

      final updatedProfile = await ProfileApiService.updateProfile(
        fullName: trimmedName,
        phoneNumber: trimmedPhone.isEmpty ? null : trimmedPhone,
        clearPhoneNumber: trimmedPhone.isEmpty,
        avatarUrl: uploadedAvatarUrl,
        clearAvatar: _removeAvatarRequested,
        preferences: preservedPrefs,
      );

      final effectiveAvatar = _removeAvatarRequested
          ? null
          : (uploadedAvatarUrl ?? updatedProfile.avatarUrl);

      await authProvider.updateLocalProfile(
        fullName: updatedProfile.fullName ?? trimmedName,
        phoneNumber:
            updatedProfile.phoneNumber ??
            (trimmedPhone.isEmpty ? null : trimmedPhone),
        clearPhoneNumber: trimmedPhone.isEmpty,
        avatarUrl: effectiveAvatar,
        clearAvatarUrl: _removeAvatarRequested,
      );
      await authProvider.refreshProfile();

      if (mounted) {
        setState(() => _isSaving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Profile details updated.'),
            backgroundColor: AppColors.success,
            behavior: SnackBarBehavior.floating,
          ),
        );
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isSaving = false;
          _errorMessage = e.toString().replaceAll('Exception: ', '');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().currentUser;
    final email = _profile?.email ?? user?.email ?? '';
    final displayName = _nameController.text.trim().isNotEmpty
        ? _nameController.text.trim()
        : (user?.displayName ?? email);
    final effectiveAvatar = _removeAvatarRequested
        ? null
        : (_profile?.avatarUrl ?? user?.avatarUrl);
    final createdAt = _profile?.createdAt ?? user?.createdAt;
    final isPro =
        _profile?.isProAccount ??
        (user?.isSubscriptionActive == true || user?.hasCloudAccess == true);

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
          context.l10n.editProfile,
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
        ),
      ),
      body: _isLoading
          ? const Center(
              child: CircularProgressIndicator(color: AppColors.primary),
            )
          : SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: AppColors.border),
                        boxShadow: AppColors.subtleShadow,
                      ),
                      child: Column(
                        children: [
                          ProfileAvatarWidget(
                            avatarUrl: effectiveAvatar,
                            localImageFile: _pendingAvatarFile,
                            displayName: displayName,
                            email: email,
                            size: 90,
                            onEditTap: _isSaving ? null : _showPhotoPickerSheet,
                          ),
                          const SizedBox(height: 12),
                          TextButton.icon(
                            onPressed: _isSaving ? null : _showPhotoPickerSheet,
                            icon: const Icon(
                              Icons.photo_camera_outlined,
                              size: 18,
                            ),
                            label: const Text('Change Profile Picture'),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: isPro
                                      ? const Color(0xFFFEF3C7)
                                      : AppColors.primarySoft,
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Text(
                                  isPro ? 'PRO ACCOUNT' : 'FREE ACCOUNT',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: isPro
                                        ? const Color(0xFFB45309)
                                        : AppColors.primary,
                                  ),
                                ),
                              ),
                              if (createdAt != null) ...[
                                const SizedBox(width: 8),
                                Text(
                                  'Joined ${DateFormat('MMM y').format(createdAt.toLocal())}',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    if (_errorMessage != null)
                      Container(
                        margin: const EdgeInsets.only(bottom: 16),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppColors.errorSoft,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: AppColors.error.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.error_outline_rounded,
                              color: AppColors.error,
                              size: 20,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                _errorMessage!,
                                style: const TextStyle(
                                  color: AppColors.error,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Personal Information',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: AppColors.text,
                            ),
                          ),
                          const SizedBox(height: 16),
                          TextFormField(
                            key: const ValueKey('edit_profile_name_field'),
                            controller: _nameController,
                            enabled: !_isSaving,
                            textCapitalization: TextCapitalization.words,
                            decoration: InputDecoration(
                              labelText: context.l10n.fullName,
                              prefixIcon: const Icon(
                                Icons.person_outline_rounded,
                              ),
                            ),
                            validator: (val) {
                              final trimmed = val?.trim() ?? '';
                              if (trimmed.isEmpty) {
                                return 'Full name is required';
                              }
                              if (trimmed.length < 2) {
                                return 'Enter at least 2 characters';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 16),
                          TextFormField(
                            key: const ValueKey('edit_profile_phone_field'),
                            controller: _phoneController,
                            enabled: !_isSaving,
                            keyboardType: TextInputType.phone,
                            decoration: const InputDecoration(
                              labelText: 'Phone Number',
                              hintText: '+1 555 123 4567',
                              prefixIcon: Icon(Icons.phone_outlined),
                            ),
                            validator: (val) {
                              final trimmed = val?.trim() ?? '';
                              if (trimmed.isEmpty) return null;
                              if (!_phoneRegex.hasMatch(trimmed)) {
                                return 'Enter a valid phone number (7–20 digits)';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 16),
                          TextFormField(
                            initialValue: email,
                            readOnly: true,
                            decoration: InputDecoration(
                              labelText: 'Email Address',
                              prefixIcon: const Icon(
                                Icons.mail_outline_rounded,
                              ),
                              suffixIcon: Tooltip(
                                message:
                                    'Account email is verified and read-only',
                                child: Icon(
                                  Icons.verified_user_rounded,
                                  color: AppColors.primary.withValues(
                                    alpha: 0.8,
                                  ),
                                  size: 20,
                                ),
                              ),
                              filled: true,
                              fillColor: AppColors.surfaceMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            key: const ValueKey('edit_profile_cancel_btn'),
                            onPressed: _isSaving
                                ? null
                                : () => Navigator.of(context).pop(false),
                            child: Text(context.l10n.cancel),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          flex: 2,
                          child: ElevatedButton.icon(
                            key: const ValueKey('edit_profile_save_btn'),
                            onPressed: _isSaving ? null : _saveChanges,
                            icon: _isSaving
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Icon(Icons.check_rounded, size: 18),
                            label: Text(
                              _isSaving ? 'Saving...' : 'Save Changes',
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
}
