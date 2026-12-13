import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

/// Safe URL launcher utility supporting external web browser,
/// email composition, and telephone dialing.
class UrlLauncherUtils {
  /// Validates whether a URL has a supported scheme (http, https, mailto, tel)
  static bool isValidUrl(String urlString) {
    if (urlString.trim().isEmpty) return false;
    final uri = Uri.tryParse(urlString.trim());
    if (uri == null || !uri.hasScheme) return false;
    return [
      'http',
      'https',
      'mailto',
      'tel',
    ].contains(uri.scheme.toLowerCase());
  }

  /// Launches an HTTPS website in external browser or in-app browser view
  static Future<bool> openUrl(
    String urlString, {
    LaunchMode mode = LaunchMode.externalApplication,
  }) async {
    try {
      final uri = Uri.parse(urlString.trim());
      if (await canLaunchUrl(uri)) {
        return await launchUrl(uri, mode: mode);
      }
      return false;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[UrlLauncherUtils] Failed to launch $urlString: $e');
      }
      return false;
    }
  }

  /// Launches default mail client with prefilled recipient and subject
  static Future<bool> composeEmail({
    required String recipient,
    String subject = '',
    String body = '',
  }) async {
    final query = <String>[];
    if (subject.isNotEmpty)
      query.add('subject=${Uri.encodeComponent(subject)}');
    if (body.isNotEmpty) query.add('body=${Uri.encodeComponent(body)}');

    final uri = Uri.parse('mailto:$recipient?${query.join('&')}');
    return await openUrl(uri.toString());
  }
}
