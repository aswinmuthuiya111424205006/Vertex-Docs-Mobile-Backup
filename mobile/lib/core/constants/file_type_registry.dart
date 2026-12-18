import 'package:flutter/material.dart';

import '../../features/text_editor/models/text_file_model.dart';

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
      mimeType:
          'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      displayName: 'Excel Spreadsheet',
      isEditableInApp: true,
      isViewableInApp: true,
      icon: Icons.table_chart_rounded,
    ),
    'xls': FileTypeInfo(
      extension: 'xls',
      mimeType: 'application/vnd.ms-excel',
      displayName: 'Excel Spreadsheet (Legacy)',
      isEditableInApp: true,
      isViewableInApp: true,
      icon: Icons.table_chart_rounded,
    ),
    'pptx': FileTypeInfo(
      extension: 'pptx',
      mimeType: 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
      displayName: 'PowerPoint Presentation',
      isEditableInApp: true,
      isViewableInApp: true,
      icon: Icons.slideshow_rounded,
    ),
    'ppt': FileTypeInfo(
      extension: 'ppt',
      mimeType: 'application/vnd.ms-powerpoint',
      displayName: 'PowerPoint Presentation (Legacy)',
      isEditableInApp: true,
      isViewableInApp: true,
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
    'gif': FileTypeInfo(
      extension: 'gif',
      mimeType: 'image/gif',
      displayName: 'GIF Image',
      isEditableInApp: false,
      isViewableInApp: true,
      icon: Icons.gif_box_rounded,
    ),
    'rtf': FileTypeInfo(
      extension: 'rtf',
      mimeType: 'application/rtf',
      displayName: 'Rich Text Format',
      isEditableInApp: false,
      isViewableInApp: true,
      icon: Icons.text_fields_rounded,
    ),
    'odt': FileTypeInfo(
      extension: 'odt',
      mimeType: 'application/vnd.oasis.opendocument.text',
      displayName: 'OpenDocument Text',
      isEditableInApp: false,
      isViewableInApp: true,
      icon: Icons.description_outlined,
    ),
    'ods': FileTypeInfo(
      extension: 'ods',
      mimeType: 'application/vnd.oasis.opendocument.spreadsheet',
      displayName: 'OpenDocument Spreadsheet',
      isEditableInApp: false,
      isViewableInApp: true,
      icon: Icons.table_chart_outlined,
    ),
    'html': FileTypeInfo(
      extension: 'html',
      mimeType: 'text/html',
      displayName: 'HTML Web Document',
      isEditableInApp: false,
      isViewableInApp: true,
      icon: Icons.code_rounded,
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
    final direct = _registry[ext];
    if (direct != null) return direct;
    final textFmt = TextFormatRegistry.formats[ext];
    if (textFmt != null) {
      return FileTypeInfo(
        extension: textFmt.extension,
        mimeType: textFmt.mimeType,
        displayName: textFmt.displayName,
        isEditableInApp: true,
        isViewableInApp: true,
        icon: Icons.description_outlined,
      );
    }
    return null;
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

  /// Checks if file is an Excel spreadsheet (XLS/XLSX)
  static bool isExcel(String pathOrExt) {
    final ext = extractExtension(pathOrExt);
    return ext == 'xls' || ext == 'xlsx';
  }

  /// Checks if file is a PowerPoint presentation (PPT/PPTX)
  static bool isPowerPoint(String pathOrExt) {
    final ext = extractExtension(pathOrExt);
    return ext == 'ppt' || ext == 'pptx';
  }

  /// Checks if file is supported by the Collabora Office editor (DOC/DOCX/XLS/XLSX/PPT/PPTX)
  static bool isCollaboraOfficeFormat(String pathOrExt) {
    return isWord(pathOrExt) || isExcel(pathOrExt) || isPowerPoint(pathOrExt);
  }

  /// Checks if file is an Excel or PowerPoint document (XLS/XLSX/PPT/PPTX)
  static bool isSpreadsheetOrPresentation(String pathOrExt) {
    return isExcel(pathOrExt) || isPowerPoint(pathOrExt);
  }

  /// Checks if file is an Image (JPG/JPEG/PNG/WEBP)
  static bool isImage(String pathOrExt) {
    final ext = extractExtension(pathOrExt);
    return ext == 'jpg' || ext == 'jpeg' || ext == 'png' || ext == 'webp';
  }

  /// Checks if file is an Archive (ZIP)
  static bool isArchive(String pathOrExt) =>
      extractExtension(pathOrExt) == 'zip';

  /// Checks if file is a supported text/code/config/markdown/RTF document.
  static bool isTextDocument(String pathOrExt) =>
      TextFormatRegistry.isSupportedExtension(pathOrExt);
}
