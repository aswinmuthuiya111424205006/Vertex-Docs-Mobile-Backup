import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// Cryptographic utilities for document integrity, SHA-256 checksums,
/// and client-side verification.
class CryptoUtils {
  /// Computes the SHA-256 hex string for a given byte array.
  static String calculateSha256(Uint8List bytes) {
    final digest = sha256.convert(bytes);
    return digest.toString();
  }

  /// Computes the SHA-256 hex string for a given string input.
  static String calculateStringSha256(String input) {
    return calculateSha256(Uint8List.fromList(utf8.encode(input)));
  }

  /// Computes the SHA-256 hex string for a local file asynchronously.
  static Future<String> calculateFileSha256(File file) async {
    final bytes = await file.readAsBytes();
    return calculateSha256(bytes);
  }

  /// Verifies whether a given file matches an expected SHA-256 checksum.
  static Future<bool> verifyFileChecksum(
    File file,
    String expectedChecksum,
  ) async {
    final computed = await calculateFileSha256(file);
    return computed.toLowerCase() == expectedChecksum.toLowerCase().trim();
  }
}
