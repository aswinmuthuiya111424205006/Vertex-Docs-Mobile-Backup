import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import '../constants/api_endpoints.dart';
import '../storage/preference_storage.dart';
import '../storage/token_storage.dart';
import 'api_exceptions.dart';

class ApiClient {
  static const Duration loginTimeout = Duration(seconds: 30);
  static const Duration defaultTimeout = Duration(seconds: 15);
  static const Duration aiTimeout = Duration(seconds: 60);

  static http.Client _client = http.Client();

  @visibleForTesting
  static void setHttpClientForTesting(http.Client client) {
    _client = client;
  }

  @visibleForTesting
  static void resetHttpClientForTesting() {
    _client = http.Client();
    _refreshFuture = null;
  }

  // Callback to notify app on critical authorization loss (forces re-login)
  static void Function()? onAuthenticationLost;

  /// Directly tests health endpoint for a given base URL or currently active base URL.
  /// Does not modify stored preferences or require authentication.
  static Future<http.Response> checkHealthDirect({
    String? baseUrl,
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final base = baseUrl != null && baseUrl.trim().isNotEmpty
        ? ApiConfig.normalizeUrl(baseUrl)
        : await PreferenceStorage.getBaseUrl();
    final cleanBase = base.endsWith('/')
        ? base.substring(0, base.length - 1)
        : base;
    final healthUrl = '$cleanBase${ApiEndpoints.health}';
    return await _client
        .get(
          Uri.parse(healthUrl),
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
          },
        )
        .timeout(timeout);
  }

  static Future<String> _resolveUrl(String path) async {
    final baseUrl = await PreferenceStorage.getBaseUrl();
    final cleanBase = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    var cleanPath = path.startsWith('/') ? path : '/$path';
    if (cleanBase.endsWith('/api') && cleanPath.startsWith('/api/')) {
      cleanPath = cleanPath.substring(4);
    }
    return '$cleanBase$cleanPath';
  }

  static Future<Map<String, String>> _getHeaders({
    bool requiresAuth = true,
    Map<String, String>? extraHeaders,
  }) async {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };

    if (requiresAuth) {
      var token = await TokenStorage.getAccessToken();
      if (token == null || token.isEmpty) {
        final refreshed = await _attemptTokenRefresh();
        if (refreshed) {
          token = await TokenStorage.getAccessToken();
        }
      }
      if (token == null || token.isEmpty) {
        await TokenStorage.clearTokens();
        onAuthenticationLost?.call();
        throw UnauthorizedException('Session expired. Please sign in again.');
      }
      headers['Authorization'] = 'Bearer $token';
    }

    if (extraHeaders != null) {
      headers.addAll(extraHeaders);
    }

    return headers;
  }

  static Never _handleNetworkError(dynamic e, String url) {
    if (kDebugMode) {
      debugPrint('[ApiClient] Network error on $url [${e.runtimeType}]: $e');
    }
    if (e is TimeoutException) {
      if (url.endsWith(ApiEndpoints.login)) {
        throw NetworkException(
          'Connection timed out while waiting for the backend server to wake up. Please wait a moment and try again.',
        );
      }
      throw NetworkException(
        'Connection timed out reaching server ($url). Verify server is running and reachable.',
      );
    }
    if (e is SocketException) {
      throw NetworkException(
        'Unable to connect to backend server ($url). Check your network, server IP, or USB connection.',
      );
    }
    if (e is http.ClientException) {
      throw NetworkException(
        'Connection failed reaching $url. Ensure server is running and port 5000 is open.',
      );
    }
    if (e is HttpException) {
      throw NetworkException('HTTP protocol communication error with server.');
    }
    if (e is FormatException) {
      throw NetworkException(
        'Invalid response format received from backend server.',
      );
    }
    if (e is ApiException) {
      throw e;
    }
    throw NetworkException('Network error connecting to $url: $e');
  }

  static dynamic _handleResponse(http.Response response) {
    dynamic body;
    try {
      body = jsonDecode(response.body);
    } catch (_) {
      body = {'message': response.body};
    }

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return body;
    }

    String message = 'Request failed with status ${response.statusCode}';
    String errorType = 'Error';
    List<dynamic>? errors;

    if (body is Map) {
      if (body.containsKey('error')) {
        errorType = body['error'].toString();
      }
      if (body.containsKey('errors') && body['errors'] is List) {
        errors = body['errors'] as List<dynamic>;
        if (errors.isNotEmpty) {
          final first = errors.first;
          if (first is Map && first.containsKey('message')) {
            message = first['message'].toString();
          } else {
            message = errors.map((e) => e.toString()).join(', ');
          }
        }
      } else if (body.containsKey('message')) {
        message = body['message'].toString();
      }
    }

    // Specific HTTP status translations
    if (response.statusCode == 409) {
      message = body is Map && body.containsKey('message')
          ? body['message'].toString()
          : 'A user with this email address already exists.';
    } else if (response.statusCode == 401) {
      throw UnauthorizedException(message);
    } else if (response.statusCode >= 500) {
      if (body is Map &&
          body.containsKey('message') &&
          body['message'] != null &&
          body['message'].toString().trim().isNotEmpty) {
        message = body['message'].toString();
      } else {
        message =
            'Internal server error occurred (${response.statusCode}). Please try again later.';
      }
    }

    if (kDebugMode) {
      debugPrint(
        '[ApiClient] HTTP ${response.statusCode} ($errorType): $message',
      );
    }

    throw ApiException(
      statusCode: response.statusCode,
      errorType: errorType,
      message: message,
      errors: errors,
      rawBody: body is Map<String, dynamic>
          ? body
          : (body is Map ? Map<String, dynamic>.from(body) : null),
    );
  }

  static Future<dynamic> get(
    String path, {
    bool requiresAuth = true,
    Map<String, String>? headers,
  }) async {
    String? resolvedUrl;
    try {
      resolvedUrl = await _resolveUrl(path);
      final finalHeaders = await _getHeaders(
        requiresAuth: requiresAuth,
        extraHeaders: headers,
      );
      final timeoutDuration =
          path.contains('/ollama/') || path.contains('/assistant/')
          ? const Duration(seconds: 45)
          : const Duration(seconds: 15);
      final response = await _client
          .get(Uri.parse(resolvedUrl), headers: finalHeaders)
          .timeout(timeoutDuration);

      if (response.statusCode == 401 && requiresAuth) {
        final refreshed = await _attemptTokenRefresh();
        if (refreshed) {
          final retriedHeaders = await _getHeaders(
            requiresAuth: true,
            extraHeaders: headers,
          );
          final retryResponse = await _client
              .get(Uri.parse(resolvedUrl), headers: retriedHeaders)
              .timeout(const Duration(seconds: 15));
          return _handleResponse(retryResponse);
        }
      }

      return _handleResponse(response);
    } catch (e) {
      if (e is ApiException) rethrow;
      _handleNetworkError(e, resolvedUrl ?? path);
    }
  }

  static Future<dynamic> post(
    String path, {
    dynamic body,
    bool requiresAuth = true,
    Map<String, String>? headers,
  }) async {
    String? resolvedUrl;
    try {
      resolvedUrl = await _resolveUrl(path);
      final finalHeaders = await _getHeaders(
        requiresAuth: requiresAuth,
        extraHeaders: headers,
      );
      final encodedBody = body != null
          ? (body is String ? body : jsonEncode(body))
          : null;
      final timeoutDuration =
          path.contains('/ollama/') || path.contains('/assistant/')
          ? aiTimeout
          : path == ApiEndpoints.login
          ? loginTimeout
          : defaultTimeout;
      final response = await _client
          .post(
            Uri.parse(resolvedUrl),
            headers: finalHeaders,
            body: encodedBody,
          )
          .timeout(timeoutDuration);

      if (response.statusCode == 401 &&
          requiresAuth &&
          path != ApiEndpoints.login &&
          path != ApiEndpoints.refresh) {
        final refreshed = await _attemptTokenRefresh();
        if (refreshed) {
          final retriedHeaders = await _getHeaders(
            requiresAuth: true,
            extraHeaders: headers,
          );
          final retryResponse = await _client
              .post(
                Uri.parse(resolvedUrl),
                headers: retriedHeaders,
                body: encodedBody,
              )
              .timeout(timeoutDuration);
          return _handleResponse(retryResponse);
        }
      }

      return _handleResponse(response);
    } catch (e) {
      if (e is ApiException) rethrow;
      _handleNetworkError(e, resolvedUrl ?? path);
    }
  }

  static Future<dynamic> patch(
    String path, {
    dynamic body,
    bool requiresAuth = true,
    Map<String, String>? headers,
  }) async {
    String? resolvedUrl;
    try {
      resolvedUrl = await _resolveUrl(path);
      final finalHeaders = await _getHeaders(
        requiresAuth: requiresAuth,
        extraHeaders: headers,
      );
      final encodedBody = body != null
          ? (body is String ? body : jsonEncode(body))
          : null;
      final response = await _client
          .patch(
            Uri.parse(resolvedUrl),
            headers: finalHeaders,
            body: encodedBody,
          )
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 401 && requiresAuth) {
        final refreshed = await _attemptTokenRefresh();
        if (refreshed) {
          final retriedHeaders = await _getHeaders(
            requiresAuth: true,
            extraHeaders: headers,
          );
          final retryResponse = await _client
              .patch(
                Uri.parse(resolvedUrl),
                headers: retriedHeaders,
                body: encodedBody,
              )
              .timeout(const Duration(seconds: 15));
          return _handleResponse(retryResponse);
        }
      }

      return _handleResponse(response);
    } catch (e) {
      if (e is ApiException) rethrow;
      _handleNetworkError(e, resolvedUrl ?? path);
    }
  }

  static Future<dynamic> put(
    String path, {
    dynamic body,
    bool requiresAuth = true,
    Map<String, String>? headers,
  }) async {
    String? resolvedUrl;
    try {
      resolvedUrl = await _resolveUrl(path);
      final finalHeaders = await _getHeaders(
        requiresAuth: requiresAuth,
        extraHeaders: headers,
      );
      final encodedBody = body != null
          ? (body is String ? body : jsonEncode(body))
          : null;
      final response = await _client
          .put(Uri.parse(resolvedUrl), headers: finalHeaders, body: encodedBody)
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 401 && requiresAuth) {
        final refreshed = await _attemptTokenRefresh();
        if (refreshed) {
          final retriedHeaders = await _getHeaders(
            requiresAuth: true,
            extraHeaders: headers,
          );
          final retryResponse = await _client
              .put(
                Uri.parse(resolvedUrl),
                headers: retriedHeaders,
                body: encodedBody,
              )
              .timeout(const Duration(seconds: 15));
          return _handleResponse(retryResponse);
        }
      }

      return _handleResponse(response);
    } catch (e) {
      if (e is ApiException) rethrow;
      _handleNetworkError(e, resolvedUrl ?? path);
    }
  }

  static Future<dynamic> delete(
    String path, {
    bool requiresAuth = true,
    Map<String, String>? headers,
  }) async {
    String? resolvedUrl;
    try {
      resolvedUrl = await _resolveUrl(path);
      final finalHeaders = await _getHeaders(
        requiresAuth: requiresAuth,
        extraHeaders: headers,
      );
      final response = await _client
          .delete(Uri.parse(resolvedUrl), headers: finalHeaders)
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 401 && requiresAuth) {
        final refreshed = await _attemptTokenRefresh();
        if (refreshed) {
          final retriedHeaders = await _getHeaders(
            requiresAuth: true,
            extraHeaders: headers,
          );
          final retryResponse = await _client
              .delete(Uri.parse(resolvedUrl), headers: retriedHeaders)
              .timeout(const Duration(seconds: 15));
          return _handleResponse(retryResponse);
        }
      }

      return _handleResponse(response);
    } catch (e) {
      if (e is ApiException) rethrow;
      _handleNetworkError(e, resolvedUrl ?? path);
    }
  }

  static Future<dynamic> multipartPost(
    String path, {
    required List<http.MultipartFile> files,
    Map<String, String>? fields,
    bool requiresAuth = true,
  }) async {
    String? resolvedUrl;
    try {
      resolvedUrl = await _resolveUrl(path);
      final uri = Uri.parse(resolvedUrl);

      Future<http.Response> sendRequest() async {
        final request = http.MultipartRequest('POST', uri);
        if (requiresAuth) {
          var token = await TokenStorage.getAccessToken();
          if (token == null || token.isEmpty) {
            final refreshed = await _attemptTokenRefresh();
            if (refreshed) {
              token = await TokenStorage.getAccessToken();
            }
          }
          if (token == null || token.isEmpty) {
            await TokenStorage.clearTokens();
            onAuthenticationLost?.call();
            throw UnauthorizedException(
              'Session expired. Please sign in again.',
            );
          }
          request.headers['Authorization'] = 'Bearer $token';
        }
        request.headers['Accept'] = 'application/json';

        if (fields != null) {
          request.fields.addAll(fields);
        }
        for (final file in files) {
          request.files.add(file);
        }

        final streamed = await request.send().timeout(
          const Duration(seconds: 45),
        );
        return await http.Response.fromStream(streamed);
      }

      var response = await sendRequest();

      if (response.statusCode == 401 && requiresAuth) {
        final refreshed = await _attemptTokenRefresh();
        if (refreshed) {
          response = await sendRequest();
        }
      }

      return _handleResponse(response);
    } catch (e) {
      if (e is ApiException) rethrow;
      _handleNetworkError(e, resolvedUrl ?? path);
    }
  }

  static Future<Uint8List> downloadBytes(
    String path, {
    bool requiresAuth = true,
  }) async {
    String? resolvedUrl;
    try {
      resolvedUrl = await _resolveUrl(path);
      final headers = await _getHeaders(requiresAuth: requiresAuth);
      final response = await _client
          .get(Uri.parse(resolvedUrl), headers: headers)
          .timeout(const Duration(seconds: 30));

      if (response.statusCode == 401 && requiresAuth) {
        final refreshed = await _attemptTokenRefresh();
        if (refreshed) {
          final retriedHeaders = await _getHeaders(requiresAuth: true);
          final retryResponse = await _client
              .get(Uri.parse(resolvedUrl), headers: retriedHeaders)
              .timeout(const Duration(seconds: 30));
          if (retryResponse.statusCode >= 200 &&
              retryResponse.statusCode < 300) {
            return retryResponse.bodyBytes;
          }
          return _handleResponse(retryResponse);
        }
      }

      if (response.statusCode >= 200 && response.statusCode < 300) {
        return response.bodyBytes;
      }
      return _handleResponse(response);
    } catch (e) {
      if (e is ApiException) rethrow;
      _handleNetworkError(e, resolvedUrl ?? path);
    }
  }

  // Token refresh handling
  static Future<bool>? _refreshFuture;

  /// Refreshes the access token using the stored refresh token.
  /// Concurrent callers share the same in-flight refresh operation.
  static Future<bool> refreshAccessToken() => _attemptTokenRefresh();

  static Future<bool> _attemptTokenRefresh() {
    if (_refreshFuture != null) return _refreshFuture!;

    _refreshFuture = _performTokenRefresh().whenComplete(() {
      _refreshFuture = null;
    });
    return _refreshFuture!;
  }

  static Future<bool> _performTokenRefresh() async {
    try {
      final refreshToken = await TokenStorage.getRefreshToken();
      if (refreshToken == null || refreshToken.isEmpty) {
        await TokenStorage.clearTokens();
        onAuthenticationLost?.call();
        return false;
      }

      final url = await _resolveUrl(ApiEndpoints.refresh);
      final response = await _client
          .post(
            Uri.parse(url),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'refreshToken': refreshToken}),
          )
          .timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final newAccess = data['accessToken']?.toString();
        final newRefresh = data['refreshToken']?.toString();
        if (newAccess != null &&
            newAccess.isNotEmpty &&
            newRefresh != null &&
            newRefresh.isNotEmpty) {
          await TokenStorage.saveTokens(
            accessToken: newAccess,
            refreshToken: newRefresh,
          );
          return true;
        }
      }

      // Refresh failed or token revoked
      await TokenStorage.clearTokens();
      onAuthenticationLost?.call();
      return false;
    } catch (_) {
      await TokenStorage.clearTokens();
      onAuthenticationLost?.call();
      return false;
    }
  }
}
