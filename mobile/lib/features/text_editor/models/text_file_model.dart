/// High-level rendering/editing category for text-based files.
enum TextFileCategory { plainText, markdown, rtf, code, structuredData, config }

/// Supported character encodings with preservation on save.
enum TextEncodingType {
  utf8,
  utf8Bom,
  utf16Le,
  utf16Be,
  windows1252;

  String get label => switch (this) {
    TextEncodingType.utf8 => 'UTF-8',
    TextEncodingType.utf8Bom => 'UTF-8 BOM',
    TextEncodingType.utf16Le => 'UTF-16 LE',
    TextEncodingType.utf16Be => 'UTF-16 BE',
    TextEncodingType.windows1252 => 'Windows-1252',
  };
}

/// Line ending style preserved on save.
enum TextLineEnding {
  lf,
  crlf;

  String get label => switch (this) {
    TextLineEnding.lf => 'LF',
    TextLineEnding.crlf => 'CRLF',
  };

  String get chars => this == TextLineEnding.crlf ? '\r\n' : '\n';
}

/// Metadata describing a supported text/code/config file extension.
class TextFormatInfo {
  final String extension;
  final String displayName;
  final String languageName;
  final String mimeType;
  final TextFileCategory category;
  final bool showLineNumbersByDefault;

  const TextFormatInfo({
    required this.extension,
    required this.displayName,
    required this.languageName,
    required this.mimeType,
    required this.category,
    this.showLineNumbersByDefault = false,
  });

  bool get isCode => category == TextFileCategory.code;
  bool get isMarkdown => category == TextFileCategory.markdown;
  bool get isRtf => category == TextFileCategory.rtf;
  bool get isJson => extension == 'json';
  bool get isXml => extension == 'xml';
}

/// Registry of all supported plain text, Markdown, RTF, programming, and
/// configuration/data formats.
class TextFormatRegistry {
  static const Map<String, TextFormatInfo> formats = {
    // A. Normal Text Documents
    'txt': TextFormatInfo(
      extension: 'txt',
      displayName: 'Plain Text',
      languageName: 'Plain Text',
      mimeType: 'text/plain',
      category: TextFileCategory.plainText,
    ),
    'text': TextFormatInfo(
      extension: 'text',
      displayName: 'Text Document',
      languageName: 'Plain Text',
      mimeType: 'text/plain',
      category: TextFileCategory.plainText,
    ),
    'log': TextFormatInfo(
      extension: 'log',
      displayName: 'Log File',
      languageName: 'Log',
      mimeType: 'text/plain',
      category: TextFileCategory.plainText,
      showLineNumbersByDefault: true,
    ),
    'rtf': TextFormatInfo(
      extension: 'rtf',
      displayName: 'Rich Text',
      languageName: 'RTF',
      mimeType: 'application/rtf',
      category: TextFileCategory.rtf,
    ),
    'md': TextFormatInfo(
      extension: 'md',
      displayName: 'Markdown',
      languageName: 'Markdown',
      mimeType: 'text/markdown',
      category: TextFileCategory.markdown,
    ),
    'markdown': TextFormatInfo(
      extension: 'markdown',
      displayName: 'Markdown',
      languageName: 'Markdown',
      mimeType: 'text/markdown',
      category: TextFileCategory.markdown,
    ),

    // B. Programming and Source Code Files
    'dart': TextFormatInfo(
      extension: 'dart',
      displayName: 'Dart',
      languageName: 'Dart',
      mimeType: 'text/x-dart',
      category: TextFileCategory.code,
      showLineNumbersByDefault: true,
    ),
    'java': TextFormatInfo(
      extension: 'java',
      displayName: 'Java',
      languageName: 'Java',
      mimeType: 'text/x-java-source',
      category: TextFileCategory.code,
      showLineNumbersByDefault: true,
    ),
    'kt': TextFormatInfo(
      extension: 'kt',
      displayName: 'Kotlin',
      languageName: 'Kotlin',
      mimeType: 'text/x-kotlin',
      category: TextFileCategory.code,
      showLineNumbersByDefault: true,
    ),
    'kts': TextFormatInfo(
      extension: 'kts',
      displayName: 'Kotlin Script',
      languageName: 'Kotlin',
      mimeType: 'text/x-kotlin',
      category: TextFileCategory.code,
      showLineNumbersByDefault: true,
    ),
    'py': TextFormatInfo(
      extension: 'py',
      displayName: 'Python',
      languageName: 'Python',
      mimeType: 'text/x-python',
      category: TextFileCategory.code,
      showLineNumbersByDefault: true,
    ),
    'js': TextFormatInfo(
      extension: 'js',
      displayName: 'JavaScript',
      languageName: 'JavaScript',
      mimeType: 'application/javascript',
      category: TextFileCategory.code,
      showLineNumbersByDefault: true,
    ),
    'jsx': TextFormatInfo(
      extension: 'jsx',
      displayName: 'React JSX',
      languageName: 'JavaScript (JSX)',
      mimeType: 'text/jsx',
      category: TextFileCategory.code,
      showLineNumbersByDefault: true,
    ),
    'ts': TextFormatInfo(
      extension: 'ts',
      displayName: 'TypeScript',
      languageName: 'TypeScript',
      mimeType: 'application/typescript',
      category: TextFileCategory.code,
      showLineNumbersByDefault: true,
    ),
    'tsx': TextFormatInfo(
      extension: 'tsx',
      displayName: 'React TSX',
      languageName: 'TypeScript (TSX)',
      mimeType: 'text/tsx',
      category: TextFileCategory.code,
      showLineNumbersByDefault: true,
    ),
    'html': TextFormatInfo(
      extension: 'html',
      displayName: 'HTML',
      languageName: 'HTML',
      mimeType: 'text/html',
      category: TextFileCategory.code,
      showLineNumbersByDefault: true,
    ),
    'css': TextFormatInfo(
      extension: 'css',
      displayName: 'CSS',
      languageName: 'CSS',
      mimeType: 'text/css',
      category: TextFileCategory.code,
      showLineNumbersByDefault: true,
    ),
    'scss': TextFormatInfo(
      extension: 'scss',
      displayName: 'SCSS',
      languageName: 'SCSS',
      mimeType: 'text/x-scss',
      category: TextFileCategory.code,
      showLineNumbersByDefault: true,
    ),
    'c': TextFormatInfo(
      extension: 'c',
      displayName: 'C Source',
      languageName: 'C',
      mimeType: 'text/x-c',
      category: TextFileCategory.code,
      showLineNumbersByDefault: true,
    ),
    'cpp': TextFormatInfo(
      extension: 'cpp',
      displayName: 'C++ Source',
      languageName: 'C++',
      mimeType: 'text/x-c++src',
      category: TextFileCategory.code,
      showLineNumbersByDefault: true,
    ),
    'h': TextFormatInfo(
      extension: 'h',
      displayName: 'C/C++ Header',
      languageName: 'C/C++ Header',
      mimeType: 'text/x-chdr',
      category: TextFileCategory.code,
      showLineNumbersByDefault: true,
    ),
    'cs': TextFormatInfo(
      extension: 'cs',
      displayName: 'C#',
      languageName: 'C#',
      mimeType: 'text/x-csharp',
      category: TextFileCategory.code,
      showLineNumbersByDefault: true,
    ),
    'php': TextFormatInfo(
      extension: 'php',
      displayName: 'PHP',
      languageName: 'PHP',
      mimeType: 'application/x-httpd-php',
      category: TextFileCategory.code,
      showLineNumbersByDefault: true,
    ),
    'rb': TextFormatInfo(
      extension: 'rb',
      displayName: 'Ruby',
      languageName: 'Ruby',
      mimeType: 'text/x-ruby',
      category: TextFileCategory.code,
      showLineNumbersByDefault: true,
    ),
    'go': TextFormatInfo(
      extension: 'go',
      displayName: 'Go',
      languageName: 'Go',
      mimeType: 'text/x-go',
      category: TextFileCategory.code,
      showLineNumbersByDefault: true,
    ),
    'rs': TextFormatInfo(
      extension: 'rs',
      displayName: 'Rust',
      languageName: 'Rust',
      mimeType: 'text/x-rustsrc',
      category: TextFileCategory.code,
      showLineNumbersByDefault: true,
    ),
    'swift': TextFormatInfo(
      extension: 'swift',
      displayName: 'Swift',
      languageName: 'Swift',
      mimeType: 'text/x-swift',
      category: TextFileCategory.code,
      showLineNumbersByDefault: true,
    ),
    'sql': TextFormatInfo(
      extension: 'sql',
      displayName: 'SQL',
      languageName: 'SQL',
      mimeType: 'application/sql',
      category: TextFileCategory.code,
      showLineNumbersByDefault: true,
    ),
    'sh': TextFormatInfo(
      extension: 'sh',
      displayName: 'Shell Script',
      languageName: 'Shell',
      mimeType: 'application/x-sh',
      category: TextFileCategory.code,
      showLineNumbersByDefault: true,
    ),
    'bat': TextFormatInfo(
      extension: 'bat',
      displayName: 'Batch Script',
      languageName: 'Batch',
      mimeType: 'application/x-bat',
      category: TextFileCategory.code,
      showLineNumbersByDefault: true,
    ),
    'ps1': TextFormatInfo(
      extension: 'ps1',
      displayName: 'PowerShell',
      languageName: 'PowerShell',
      mimeType: 'application/x-powershell',
      category: TextFileCategory.code,
      showLineNumbersByDefault: true,
    ),

    // C. Configuration and Data Files
    'json': TextFormatInfo(
      extension: 'json',
      displayName: 'JSON',
      languageName: 'JSON',
      mimeType: 'application/json',
      category: TextFileCategory.structuredData,
      showLineNumbersByDefault: true,
    ),
    'xml': TextFormatInfo(
      extension: 'xml',
      displayName: 'XML',
      languageName: 'XML',
      mimeType: 'application/xml',
      category: TextFileCategory.structuredData,
      showLineNumbersByDefault: true,
    ),
    'yaml': TextFormatInfo(
      extension: 'yaml',
      displayName: 'YAML',
      languageName: 'YAML',
      mimeType: 'application/x-yaml',
      category: TextFileCategory.config,
      showLineNumbersByDefault: true,
    ),
    'yml': TextFormatInfo(
      extension: 'yml',
      displayName: 'YAML',
      languageName: 'YAML',
      mimeType: 'application/x-yaml',
      category: TextFileCategory.config,
      showLineNumbersByDefault: true,
    ),
    'toml': TextFormatInfo(
      extension: 'toml',
      displayName: 'TOML',
      languageName: 'TOML',
      mimeType: 'application/toml',
      category: TextFileCategory.config,
      showLineNumbersByDefault: true,
    ),
    'ini': TextFormatInfo(
      extension: 'ini',
      displayName: 'INI Config',
      languageName: 'INI',
      mimeType: 'text/plain',
      category: TextFileCategory.config,
      showLineNumbersByDefault: true,
    ),
    'env': TextFormatInfo(
      extension: 'env',
      displayName: 'Environment',
      languageName: 'ENV',
      mimeType: 'text/plain',
      category: TextFileCategory.config,
      showLineNumbersByDefault: true,
    ),
    'properties': TextFormatInfo(
      extension: 'properties',
      displayName: 'Properties',
      languageName: 'Properties',
      mimeType: 'text/plain',
      category: TextFileCategory.config,
      showLineNumbersByDefault: true,
    ),
    'config': TextFormatInfo(
      extension: 'config',
      displayName: 'Config',
      languageName: 'Config',
      mimeType: 'text/plain',
      category: TextFileCategory.config,
      showLineNumbersByDefault: true,
    ),
    'conf': TextFormatInfo(
      extension: 'conf',
      displayName: 'Config',
      languageName: 'Config',
      mimeType: 'text/plain',
      category: TextFileCategory.config,
      showLineNumbersByDefault: true,
    ),
    'csv': TextFormatInfo(
      extension: 'csv',
      displayName: 'CSV',
      languageName: 'CSV',
      mimeType: 'text/csv',
      category: TextFileCategory.config,
      showLineNumbersByDefault: true,
    ),
    'tsv': TextFormatInfo(
      extension: 'tsv',
      displayName: 'TSV',
      languageName: 'TSV',
      mimeType: 'text/tab-separated-values',
      category: TextFileCategory.config,
      showLineNumbersByDefault: true,
    ),
  };

  static bool isSupportedExtension(String pathOrExt) {
    final ext = extractExt(pathOrExt);
    return formats.containsKey(ext);
  }

  static String extractExt(String pathOrExt) {
    final name = pathOrExt.split(RegExp(r'[\\/]')).last.trim().toLowerCase();
    if (name == '.env') return 'env';
    final dot = name.lastIndexOf('.');
    if (dot != -1 && dot < name.length - 1) {
      return name.substring(dot + 1);
    }
    return name;
  }

  static TextFormatInfo resolve(String pathOrExt) {
    final ext = extractExt(pathOrExt);
    return formats[ext] ??
        const TextFormatInfo(
          extension: 'txt',
          displayName: 'Plain Text',
          languageName: 'Plain Text',
          mimeType: 'text/plain',
          category: TextFileCategory.plainText,
        );
  }
}

/// Decoded text document state including detected encoding and line endings.
class TextDocumentData {
  final String text;
  final TextEncodingType encoding;
  final TextLineEnding lineEnding;
  final int byteLength;
  final bool isLargeFile;
  final bool isReadOnlyTooLarge;

  const TextDocumentData({
    required this.text,
    required this.encoding,
    required this.lineEnding,
    required this.byteLength,
    this.isLargeFile = false,
    this.isReadOnlyTooLarge = false,
  });
}
