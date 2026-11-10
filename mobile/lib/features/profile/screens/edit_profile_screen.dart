import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/constants/app_colors.dart';
import '../../auth/providers/auth_provider.dart';
import '../services/profile_api_service.dart';

class EditProfileScreen extends StatefulWidget {
  const EditProfileScreen({super.key});

  static Future<void> show(BuildContext context) {
    return Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const EditProfileScreen()),
    );
  }

  @override
  State<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends State<EditProfileScreen> {
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  bool _isLoading = true;
  bool _isSaving = false;
  String? _selectedAvatarUrl;

  // Preferences
  String _selectedTheme = 'system';
  bool _pushNotifications = true;
  bool _emailNotifications = false;
  bool _autoSync = true;

  @override
  void initState() {
    super.initState();
    final authUser = context.read<AuthProvider>().currentUser;
    if (authUser != null) {
      _nameController.text = authUser.fullName ?? '';
      _emailController.text = authUser.email;
    }
    _fetchProfile();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _fetchProfile() async {
    setState(() => _isLoading = true);
    try {
      final profile = await ProfileApiService.getProfile();
      if (mounted) {
        setState(() {
          _nameController.text = profile.fullName ?? '';
          if (profile.email.isNotEmpty) {
            _emailController.text = profile.email;
          }
          _selectedAvatarUrl = profile.avatarUrl;
          final prefs = profile.preferences;
          _selectedTheme = prefs['theme']?.toString() ?? 'system';
          if (prefs['notifications'] is Map) {
            _pushNotifications = prefs['notifications']['push'] != false;
            _emailNotifications = prefs['notifications']['email'] == true;
          }
          _autoSync = prefs['autoSync'] != false;
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        final authUser = context.read<AuthProvider>().currentUser;
        setState(() {
          _nameController.text = authUser?.fullName ?? '';
          if (authUser?.email != null) {
            _emailController.text = authUser!.email;
          }
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _saveChanges() async {
    final newName = _nameController.text.trim();
    if (newName.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter your full name'),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }

    setState(() => _isSaving = true);

    try {
      final preferences = {
        'theme': _selectedTheme,
        'notifications': {
          'push': _pushNotifications,
          'email': _emailNotifications,
        },
        'autoSync': _autoSync,
      };

      await ProfileApiService.updateProfile(
        fullName: newName,
        avatarUrl: _selectedAvatarUrl,
        preferences: preferences,
      );

      if (!mounted) return;
      await context.read<AuthProvider>().updateLocalProfileName(newName);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Profile updated successfully'),
          backgroundColor: AppColors.success,
          behavior: SnackBarBehavior.floating,
        ),
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to update profile: $e'),
            backgroundColor: AppColors.error,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  void _showAvatarPicker() {
    final avatarPresets = [
      'https://images.unsplash.com/photo-1534528741775-53994a69daeb?w=150',
      'https://images.unsplash.com/photo-1507003211169-0a1dd7228f2d?w=150',
      'https://images.unsplash.com/photo-1494790108377-be9c29b29330?w=150',
      'https://images.unsplash.com/photo-1500648767791-00dcc994a43e?w=150',
      'https://images.unsplash.com/photo-1522075469751-3a6694fb2f61?w=150',
    ];

    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Select Profile Avatar',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.text),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 16,
              runSpacing: 16,
              alignment: WrapAlignment.center,
              children: [
                ...avatarPresets.map((url) {
                  return GestureDetector(
                    onTap: () {
                      setState(() => _selectedAvatarUrl = url);
                      Navigator.of(ctx).pop();
                    },
                    child: CircleAvatar(
                      radius: 32,
                      backgroundImage: NetworkImage(url),
                      child: _selectedAvatarUrl == url
                          ? Container(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(color: AppColors.primary, width: 3),
                              ),
                            )
                          : null,
                    ),
                  );
                }),
              ],
            ),
            const SizedBox(height: 20),
            TextButton(
              onPressed: () {
                setState(() => _selectedAvatarUrl = null);
                Navigator.of(ctx).pop();
              },
              child: const Text('Reset to Default Initials'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().currentUser;

    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: AppBar(
        title: const Text('Edit Profile'),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: AppColors.primary))
          : ListView(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              children: [
                // Avatar Header
                Center(
                  child: Stack(
                    children: [
                      Container(
                        width: 96,
                        height: 96,
                        decoration: BoxDecoration(
                          gradient: AppColors.primaryGradient,
                          shape: BoxShape.circle,
                          boxShadow: AppColors.primaryGlow,
                        ),
                        child: Center(
                          child: _selectedAvatarUrl != null
                              ? ClipOval(
                                  child: Image.network(
                                    _selectedAvatarUrl!,
                                    width: 90,
                                    height: 90,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, _, _) => Text(
                                      _nameController.text.isNotEmpty
                                          ? _nameController.text[0].toUpperCase()
                                          : 'V',
                                      style: const TextStyle(
                                        fontSize: 36,
                                        fontWeight: FontWeight.bold,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                )
                              : Text(
                                  _nameController.text.isNotEmpty
                                      ? _nameController.text[0].toUpperCase()
                                      : (user?.displayName.isNotEmpty == true
                                          ? user!.displayName[0].toUpperCase()
                                          : 'V'),
                                  style: const TextStyle(
                                    fontSize: 36,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.white,
                                  ),
                                ),
                        ),
                      ),
                      Positioned(
                        bottom: 0,
                        right: 0,
                        child: GestureDetector(
                          onTap: _showAvatarPicker,
                          child: Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceColor(context),
                              shape: BoxShape.circle,
                              boxShadow: AppColors.subtleShadow,
                            ),
                            child: Icon(
                              Icons.camera_alt_rounded,
                              size: 18,
                              color: AppColors.primaryColor(context),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),

                // Name & Email
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceCardColor(context),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: AppColors.borderColor(context)),
                    boxShadow: AppColors.subtleShadow,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Personal Info',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textColor(context),
                        ),
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: _nameController,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: AppColors.textColor(context),
                        ),
                        decoration: InputDecoration(
                          labelText: 'Full Name',
                          prefixIcon: Icon(
                            Icons.person_outline_rounded,
                            color: AppColors.primaryColor(context),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        readOnly: true,
                        enableInteractiveSelection: true,
                        controller: _emailController,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: AppColors.textColor(context),
                        ),
                        decoration: InputDecoration(
                          labelText: 'Email Address',
                          helperText: 'Registered account email (Non-changeable)',
                          helperStyle: TextStyle(
                            fontSize: 11,
                            color: AppColors.textSecondaryColor(context),
                          ),
                          prefixIcon: Icon(
                            Icons.email_outlined,
                            color: AppColors.textSecondaryColor(context),
                          ),
                          suffixIcon: const Padding(
                            padding: EdgeInsets.only(right: 12),
                            child: Icon(
                              Icons.verified_rounded,
                              color: AppColors.success,
                              size: 20,
                            ),
                          ),
                          suffixIconConstraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // Preferences
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceCardColor(context),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: AppColors.borderColor(context)),
                    boxShadow: AppColors.subtleShadow,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Application Preferences',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textColor(context),
                        ),
                      ),
                      const SizedBox(height: 14),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          Icons.brightness_medium_rounded,
                          color: AppColors.primaryColor(context),
                        ),
                        title: Text(
                          'Theme Mode',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textColor(context),
                          ),
                        ),
                        trailing: DropdownButton<String>(
                          value: _selectedTheme,
                          underline: const SizedBox(),
                          dropdownColor: AppColors.surfaceCardColor(context),
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textColor(context),
                          ),
                          items: [
                            DropdownMenuItem(
                              value: 'system',
                              child: Text(
                                'System',
                                style: TextStyle(color: AppColors.textColor(context)),
                              ),
                            ),
                            DropdownMenuItem(
                              value: 'light',
                              child: Text(
                                'Light',
                                style: TextStyle(color: AppColors.textColor(context)),
                              ),
                            ),
                            DropdownMenuItem(
                              value: 'dark',
                              child: Text(
                                'Dark',
                                style: TextStyle(color: AppColors.textColor(context)),
                              ),
                            ),
                          ],
                          onChanged: (val) {
                            if (val != null) setState(() => _selectedTheme = val);
                          },
                        ),
                      ),
                      Divider(color: AppColors.borderColor(context)),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          'Push Notifications',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textColor(context),
                          ),
                        ),
                        subtitle: Text(
                          'Workflow completions and document alerts',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondaryColor(context),
                          ),
                        ),
                        value: _pushNotifications,
                        activeThumbColor: AppColors.primaryColor(context),
                        onChanged: (val) => setState(() => _pushNotifications = val),
                      ),
                      Divider(color: AppColors.borderColor(context)),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          'Email Updates',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textColor(context),
                          ),
                        ),
                        subtitle: Text(
                          'Monthly subscription digests and security reports',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondaryColor(context),
                          ),
                        ),
                        value: _emailNotifications,
                        activeThumbColor: AppColors.primaryColor(context),
                        onChanged: (val) => setState(() => _emailNotifications = val),
                      ),
                      Divider(color: AppColors.borderColor(context)),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          'Auto-Sync Local Vault',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textColor(context),
                          ),
                        ),
                        subtitle: Text(
                          'Synchronize encrypted drafts when network connects',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondaryColor(context),
                          ),
                        ),
                        value: _autoSync,
                        activeThumbColor: AppColors.primaryColor(context),
                        onChanged: (val) => setState(() => _autoSync = val),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),

                ElevatedButton(
                  onPressed: _isSaving ? null : _saveChanges,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primaryColor(context),
                    foregroundColor: Colors.white,
                    disabledBackgroundColor: Theme.of(context).brightness == Brightness.dark
                        ? AppColors.darkDisabledBackground
                        : AppColors.disabledBackground,
                    disabledForegroundColor: Theme.of(context).brightness == Brightness.dark
                        ? AppColors.darkDisabledForeground
                        : AppColors.disabledForeground,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                  child: _isSaving
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                        )
                      : const Text('Save Profile Changes', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                ),
                const SizedBox(height: 32),
              ],
            ),
    );
  }
}
