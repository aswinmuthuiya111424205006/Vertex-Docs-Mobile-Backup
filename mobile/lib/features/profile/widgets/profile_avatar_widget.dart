import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';

class ProfileAvatarWidget extends StatelessWidget {
  final String? avatarUrl;
  final File? localImageFile;
  final String displayName;
  final String email;
  final double size;
  final VoidCallback? onEditTap;
  final bool showBorder;

  const ProfileAvatarWidget({
    super.key,
    this.avatarUrl,
    this.localImageFile,
    required this.displayName,
    required this.email,
    this.size = 64,
    this.onEditTap,
    this.showBorder = true,
  });

  String get _initials {
    final cleaned = displayName.trim();
    if (cleaned.isNotEmpty) {
      final parts = cleaned
          .split(RegExp(r'\s+'))
          .where((p) => p.isNotEmpty)
          .toList();
      if (parts.length >= 2) {
        return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
      }
      return cleaned.substring(0, cleaned.length >= 2 ? 2 : 1).toUpperCase();
    }
    final mailName = email.split('@').first;
    return mailName.isNotEmpty ? mailName[0].toUpperCase() : 'V';
  }

  Uint8List? _decodeDataUri(String? url) {
    if (url == null || !url.startsWith('data:image/')) return null;
    final commaIdx = url.indexOf(',');
    if (commaIdx < 0 || commaIdx + 1 >= url.length) return null;
    try {
      return base64Decode(url.substring(commaIdx + 1));
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final Widget imageContent;
    final decodedBytes = _decodeDataUri(avatarUrl);
    final trimmedUrl = avatarUrl?.trim() ?? '';

    if (localImageFile != null && localImageFile!.existsSync()) {
      imageContent = Image.file(
        localImageFile!,
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _buildInitialsFallback(),
      );
    } else if (decodedBytes != null) {
      imageContent = Image.memory(
        decodedBytes,
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _buildInitialsFallback(),
      );
    } else if (trimmedUrl.startsWith('http://') ||
        trimmedUrl.startsWith('https://')) {
      imageContent = Image.network(
        trimmedUrl,
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _buildInitialsFallback(),
      );
    } else {
      imageContent = _buildInitialsFallback();
    }

    return SizedBox(
      width: size + (onEditTap != null ? 6 : 0),
      height: size + (onEditTap != null ? 4 : 0),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.primarySoft,
              border: showBorder
                  ? Border.all(color: Colors.white, width: 2.5)
                  : null,
              boxShadow: showBorder
                  ? [
                      BoxShadow(
                        color: AppColors.primary.withValues(alpha: 0.14),
                        blurRadius: 10,
                        offset: const Offset(0, 3),
                      ),
                    ]
                  : null,
            ),
            child: ClipOval(child: imageContent),
          ),
          if (onEditTap != null)
            Positioned(
              right: 0,
              bottom: 0,
              child: Material(
                color: AppColors.primary,
                shape: const CircleBorder(),
                elevation: 2,
                child: InkWell(
                  key: const ValueKey('profile_avatar_edit_btn'),
                  onTap: onEditTap,
                  customBorder: const CircleBorder(),
                  child: Container(
                    padding: EdgeInsets.all(size * 0.1),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 1.8),
                    ),
                    child: Icon(
                      Icons.camera_alt_rounded,
                      size: (size * 0.22).clamp(13, 18),
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildInitialsFallback() {
    return Container(
      width: size,
      height: size,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.primarySoft, Color(0xFFD1F2E1)],
        ),
      ),
      alignment: Alignment.center,
      child: Text(
        _initials,
        style: TextStyle(
          color: AppColors.primary,
          fontSize: (size * 0.36).clamp(14, 34),
          fontWeight: FontWeight.w800,
          letterSpacing: -0.5,
        ),
      ),
    );
  }
}
