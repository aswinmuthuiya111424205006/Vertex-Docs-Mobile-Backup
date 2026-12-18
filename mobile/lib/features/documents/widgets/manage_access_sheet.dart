import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/jm_editor_theme.dart';
import '../models/document_permission_model.dart';
import '../services/document_permission_service.dart';

/// Google Docs / Sheets-style Manage Access bottom sheet for document-level
/// Owner / Editor / Viewer permissions and general link access.
class ManageAccessSheet extends StatefulWidget {
  final String documentId;
  final String fileName;
  final DocumentPermissionsInfo? initialInfo;
  final ValueChanged<DocumentPermissionsInfo>? onPermissionsUpdated;

  const ManageAccessSheet({
    super.key,
    required this.documentId,
    required this.fileName,
    this.initialInfo,
    this.onPermissionsUpdated,
  });

  static Future<void> show(
    BuildContext context, {
    required String documentId,
    required String fileName,
    DocumentPermissionsInfo? initialInfo,
    ValueChanged<DocumentPermissionsInfo>? onPermissionsUpdated,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => ManageAccessSheet(
        documentId: documentId,
        fileName: fileName,
        initialInfo: initialInfo,
        onPermissionsUpdated: onPermissionsUpdated,
      ),
    );
  }

  @override
  State<ManageAccessSheet> createState() => _ManageAccessSheetState();
}

class _ManageAccessSheetState extends State<ManageAccessSheet> {
  DocumentPermissionsInfo? _info;
  bool _isLoading = true;
  bool _isBusy = false;
  String? _error;

  final TextEditingController _emailCtrl = TextEditingController();
  DocumentRole _inviteRole = DocumentRole.viewer;

  @override
  void initState() {
    super.initState();
    _info = widget.initialInfo;
    _load();
  }

  @override
  void dispose() {
    _emailCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final fetched = await DocumentPermissionService.getPermissions(
        widget.documentId,
      );
      if (mounted) {
        setState(() {
          _info = fetched;
          _isLoading = false;
        });
        widget.onPermissionsUpdated?.call(fetched);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _error = _info == null ? 'Unable to load permissions: $e' : null;
        });
      }
    }
  }

  Future<void> _sendInvite() async {
    final email = _emailCtrl.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      setState(() => _error = 'Enter a valid email address.');
      return;
    }
    setState(() {
      _isBusy = true;
      _error = null;
    });
    try {
      await DocumentPermissionService.grantAccess(
        documentId: widget.documentId,
        email: email,
        role: _inviteRole,
      );
      _emailCtrl.clear();
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Invitation sent to $email as ${_inviteRole.displayLabel}',
            ),
            backgroundColor: JmEditorTheme.forestGreen,
          ),
        );
      }
    } catch (e) {
      if (mounted) setState(() => _error = 'Failed to grant access: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _changeRole(
    DocumentCollaborator collab,
    DocumentRole role,
  ) async {
    setState(() => _isBusy = true);
    try {
      await DocumentPermissionService.updatePermission(
        documentId: widget.documentId,
        permissionId: collab.id,
        role: role,
      );
      await _load();
    } catch (e) {
      if (mounted) setState(() => _error = 'Failed to update role: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _revoke(DocumentCollaborator collab) async {
    setState(() => _isBusy = true);
    try {
      await DocumentPermissionService.revokePermission(
        documentId: widget.documentId,
        permissionId: collab.id,
      );
      await _load();
    } catch (e) {
      if (mounted) setState(() => _error = 'Failed to remove access: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _updateGeneralAccess(
    GeneralAccessMode mode,
    DocumentRole linkRole,
  ) async {
    setState(() => _isBusy = true);
    try {
      await DocumentPermissionService.updateGeneralAccess(
        documentId: widget.documentId,
        generalAccess: mode,
        linkPermission: linkRole,
      );
      await _load();
    } catch (e) {
      if (mounted)
        setState(() => _error = 'Failed to update general access: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final info = _info;
    final isOwner = info?.currentUserRole.isOwner ?? false;

    return Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 14,
        bottom: MediaQuery.viewInsetsOf(context).bottom + 16,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.admin_panel_settings_outlined,
                  color: JmEditorTheme.forestGreen,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Manage Access',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF111827),
                        ),
                      ),
                      Text(
                        info?.fileName.isNotEmpty == true
                            ? info!.fileName
                            : widget.fileName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.black54,
                        ),
                      ),
                    ],
                  ),
                ),
                if (info != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: JmEditorTheme.emerald.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      'You: ${info.currentUserRole.displayLabel}',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: JmEditorTheme.forestGreen,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (_isLoading && info == null)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 28),
                child: Center(
                  child: CircularProgressIndicator(
                    color: JmEditorTheme.forestGreen,
                  ),
                ),
              )
            else ...[
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(
                    _error!,
                    style: const TextStyle(fontSize: 12, color: Colors.red),
                  ),
                ),
              if (isOwner) ...[
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const ValueKey('manage_access_email_field'),
                        controller: _emailCtrl,
                        keyboardType: TextInputType.emailAddress,
                        decoration: InputDecoration(
                          hintText: 'Add people by email',
                          isDense: true,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    DropdownButton<DocumentRole>(
                      key: const ValueKey('manage_access_role_dropdown'),
                      value: _inviteRole,
                      items: const [
                        DropdownMenuItem(
                          value: DocumentRole.viewer,
                          child: Text('Viewer'),
                        ),
                        DropdownMenuItem(
                          value: DocumentRole.editor,
                          child: Text('Editor'),
                        ),
                      ],
                      onChanged: _isBusy
                          ? null
                          : (r) {
                              if (r != null) setState(() => _inviteRole = r);
                            },
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    key: const ValueKey('manage_access_invite_btn'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: JmEditorTheme.forestGreen,
                      foregroundColor: Colors.white,
                    ),
                    icon: const Icon(Icons.send_rounded, size: 16),
                    label: const Text('Send Invitation'),
                    onPressed: _isBusy ? null : _sendInvite,
                  ),
                ),
                const SizedBox(height: 14),
              ],
              const Text(
                'People with access',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: Colors.black54,
                ),
              ),
              const SizedBox(height: 6),
              if (info != null)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const CircleAvatar(
                    radius: 16,
                    backgroundColor: JmEditorTheme.forestGreen,
                    child: Icon(Icons.person, size: 16, color: Colors.white),
                  ),
                  title: Text(
                    info.ownerName?.isNotEmpty == true
                        ? info.ownerName!
                        : info.ownerEmail,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    info.ownerEmail,
                    style: const TextStyle(fontSize: 11),
                  ),
                  trailing: const Text(
                    'Owner',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: JmEditorTheme.forestGreen,
                    ),
                  ),
                ),
              if (info != null)
                for (final c in info.collaborators)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(
                      radius: 16,
                      backgroundColor: Colors.grey.shade200,
                      child: Text(
                        c.email.isNotEmpty ? c.email[0].toUpperCase() : '?',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Colors.black87,
                        ),
                      ),
                    ),
                    title: Text(
                      c.fullName?.isNotEmpty == true ? c.fullName! : c.email,
                      style: const TextStyle(fontSize: 13),
                    ),
                    subtitle: Text(
                      c.email,
                      style: const TextStyle(fontSize: 11),
                    ),
                    trailing: isOwner
                        ? Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              DropdownButton<DocumentRole>(
                                value: c.permissionRole,
                                underline: const SizedBox.shrink(),
                                items: const [
                                  DropdownMenuItem(
                                    value: DocumentRole.viewer,
                                    child: Text('Viewer'),
                                  ),
                                  DropdownMenuItem(
                                    value: DocumentRole.editor,
                                    child: Text('Editor'),
                                  ),
                                ],
                                onChanged: _isBusy
                                    ? null
                                    : (r) {
                                        if (r != null) _changeRole(c, r);
                                      },
                              ),
                              IconButton(
                                icon: const Icon(
                                  Icons.close_rounded,
                                  size: 18,
                                  color: Colors.red,
                                ),
                                tooltip: 'Remove access',
                                onPressed: _isBusy ? null : () => _revoke(c),
                              ),
                            ],
                          )
                        : Text(
                            c.permissionRole.displayLabel,
                            style: const TextStyle(fontSize: 12),
                          ),
                  ),
              const Divider(height: 20),
              const Text(
                'General access',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: Colors.black54,
                ),
              ),
              const SizedBox(height: 6),
              if (info != null)
                Row(
                  children: [
                    Icon(
                      info.generalAccess == GeneralAccessMode.anyoneWithLink
                          ? Icons.link_rounded
                          : Icons.lock_outline_rounded,
                      color: JmEditorTheme.forestGreen,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: isOwner
                          ? DropdownButton<GeneralAccessMode>(
                              key: const ValueKey(
                                'manage_access_general_dropdown',
                              ),
                              isExpanded: true,
                              value: info.generalAccess,
                              items: const [
                                DropdownMenuItem(
                                  value: GeneralAccessMode.restricted,
                                  child: Text('Restricted (Invited only)'),
                                ),
                                DropdownMenuItem(
                                  value: GeneralAccessMode.anyoneWithLink,
                                  child: Text('Anyone with the link'),
                                ),
                              ],
                              onChanged: _isBusy
                                  ? null
                                  : (m) {
                                      if (m != null) {
                                        _updateGeneralAccess(
                                          m,
                                          info.linkPermission,
                                        );
                                      }
                                    },
                            )
                          : Text(
                              info.generalAccess ==
                                      GeneralAccessMode.anyoneWithLink
                                  ? 'Anyone with the link (${info.linkPermission.displayLabel})'
                                  : 'Restricted (Only invited people)',
                              style: const TextStyle(fontSize: 13),
                            ),
                    ),
                    if (isOwner &&
                        info.generalAccess == GeneralAccessMode.anyoneWithLink)
                      DropdownButton<DocumentRole>(
                        value: info.linkPermission,
                        items: const [
                          DropdownMenuItem(
                            value: DocumentRole.viewer,
                            child: Text('Viewer'),
                          ),
                          DropdownMenuItem(
                            value: DocumentRole.editor,
                            child: Text('Editor'),
                          ),
                        ],
                        onChanged: _isBusy
                            ? null
                            : (r) {
                                if (r != null) {
                                  _updateGeneralAccess(info.generalAccess, r);
                                }
                              },
                      ),
                  ],
                ),
              if (info != null &&
                  info.generalAccess == GeneralAccessMode.anyoneWithLink &&
                  info.shareToken != null)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    icon: const Icon(Icons.copy_rounded, size: 16),
                    label: const Text('Copy Link'),
                    onPressed: () {
                      Clipboard.setData(
                        ClipboardData(
                          text: 'vertexdocs://shared/${info.shareToken}',
                        ),
                      );
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Share link copied')),
                      );
                    },
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
