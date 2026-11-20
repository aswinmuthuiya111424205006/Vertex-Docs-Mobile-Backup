import 'package:flutter/material.dart';

/// Centralized File Type and MIME Type Registry for JM Doxs
///
/// Encapsulates MIME types, display labels, icons, and in-app capability
/// checks for all supported document and media formats.
class FileTypeInfo {
  final String extension;
  final String mimeType;
  final String displayName;
  final bool isEditableInApp;
  final bool isViewableInApp;
  final IconData icon;

  const FileTypeInfo({
    required this.extension,
    required this.mimeType,
    required this.displayName,
    required this.isEditableInApp,
    required this.isViewableInApp,
    required this.icon,
  });
}

class FileTypeRegistry {
  static const Map<String, FileTypeInfo> _registry = {
    'pdf': FileTypeInfo(
      extension: 'pdf',
      mimeType: 'application/pdf',
      displayName: 'PDF Document',
      isEditableInApp: true,
      isViewableInApp: true,
      icon: Icons.picture_as_pdf_rounded,
    ),
    'doc': FileTypeInfo(
      extension: 'doc',
      mimeType: 'application/msword',
      displayName: 'Word Document (Legacy)',
      isEditableInApp: true,
      isViewableInApp: true,
      icon: Icons.description_rounded,
    ),
    'docx': FileTypeInfo(
      extension: 'docx',
      mimeType: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      displayName: 'Word Document (OpenXML)',
      isEditableInApp: true,
      isViewableInApp: true,
      icon: Icons.description_rounded,
    ),
    'xlsx': FileTypeInfo(
      extension: 'xlsx',
      mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      displayName: 'Excel Spreadsheet',
      isEditableInApp: false,
      isViewableInApp: true,
      icon: Icons.table_chart_rounded,
    ),
    'xls': FileTypeInfo(
      extension: 'xls',
      mimeType: 'application/vnd.ms-excel',
      displayName: 'Excel Spreadsheet (Legacy)',
      isEditableInApp: false,
      isViewableInApp: true,
      icon: Icons.table_chart_rounded,
    ),
    'pptx': FileTypeInfo(
      extension: 'pptx',
      mimeType: 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
      displayName: 'PowerPoint Presentation',
      isEditableInApp: false,
      isViewableInApp: false,
      icon: Icons.slideshow_rounded,
    ),
    'ppt': FileTypeInfo(
      extension: 'ppt',
      mimeType: 'application/vnd.ms-powerpoint',
      displayName: 'PowerPoint Presentation (Legacy)',
      isEditableInApp: false,
      isViewableInApp: false,
      icon: Icons.slideshow_rounded,
    ),
    'txt': FileTypeInfo(
      extension: 'txt',
      mimeType: 'text/plain',
      displayName: 'Plain Text File',
      isEditableInApp: true,
      isViewableInApp: true,
      icon: Icons.text_snippet_rounded,
    ),
    'csv': FileTypeInfo(
      extension: 'csv',
      mimeType: 'text/csv',
      displayName: 'CSV Data Sheet',
      isEditableInApp: false,
      isViewableInApp: true,
      icon: Icons.view_column_rounded,
    ),
    'jpg': FileTypeInfo(
      extension: 'jpg',
      mimeType: 'image/jpeg',
      displayName: 'JPEG Image',
      isEditableInApp: true,
      isViewableInApp: true,
      icon: Icons.image_rounded,
    ),
    'jpeg': FileTypeInfo(
      extension: 'jpeg',
      mimeType: 'image/jpeg',
      displayName: 'JPEG Image',
      isEditableInApp: true,
      isViewableInApp: true,
      icon: Icons.image_rounded,
    ),
    'png': FileTypeInfo(
      extension: 'png',
      mimeType: 'image/png',
      displayName: 'PNG Image',
      isEditableInApp: true,
      isViewableInApp: true,
      icon: Icons.image_rounded,
    ),
    'webp': FileTypeInfo(
      extension: 'webp',
      mimeType: 'image/webp',
      displayName: 'WebP Image',
      isEditableInApp: false,
      isViewableInApp: true,
      icon: Icons.image_rounded,
    ),
    'zip': FileTypeInfo(
      extension: 'zip',
      mimeType: 'application/zip',
      displayName: 'ZIP Archive',
      isEditableInApp: false,
      isViewableInApp: false,
      icon: Icons.archive_rounded,
    ),
  };

  /// Extracts the lower-case file extension from a path or file name.
  static String extractExtension(String pathOrName) {
    final clean = pathOrName.trim().toLowerCase();
    final dotIndex = clean.lastIndexOf('.');
    if (dotIndex != -1 && dotIndex < clean.length - 1) {
      return clean.substring(dotIndex + 1);
    }
    return clean;
  }

  /// Looks up [FileTypeInfo] for a path or extension.
  static FileTypeInfo? lookup(String pathOrExt) {
    final ext = extractExtension(pathOrExt);
    return _registry[ext];
  }

  /// Returns the MIME type for a given path or extension.
  static String getMimeType(String pathOrExt) {
    final info = lookup(pathOrExt);
    return info?.mimeType ?? 'application/octet-stream';
  }

  /// Returns whether this document format can be opened inside JM Doxs.
  static bool canOpenInApp(String pathOrExt) {
    final info = lookup(pathOrExt);
    return info?.isViewableInApp ?? false;
  }

  /// Returns whether this document format can be edited inside JM Doxs.
  static bool canEditInApp(String pathOrExt) {
    final info = lookup(pathOrExt);
    return info?.isEditableInApp ?? false;
  }

  /// Checks if file is a PDF
  static bool isPdf(String pathOrExt) => extractExtension(pathOrExt) == 'pdf';

  /// Checks if file is a Word document (DOC/DOCX)
  static bool isWord(String pathOrExt) {
    final ext = extractExtension(pathOrExt);
    return ext == 'doc' || ext == 'docx';
  }

  /// Checks if file is an Image (JPG/JPEG/PNG/WEBP)
  static bool isImage(String pathOrExt) {
    final ext = extractExtension(pathOrExt);
    return ext == 'jpg' || ext == 'jpeg' || ext == 'png' || ext == 'webp';
  }

  /// Checks if file is an Archive (ZIP)
  static bool isArchive(String pathOrExt) => extractExtension(pathOrExt) == 'zip';
}
