import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../../../core/config/api_config.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_exceptions.dart';
import '../../../core/storage/preference_storage.dart';
import '../../../core/storage/token_storage.dart';
import '../models/user_model.dart';
import '../services/auth_api_service.dart';

class AuthProvider extends ChangeNotifier {
  UserModel? _currentUser;
  bool _isLoading = false;
  String? _errorMessage;
  bool _isInitialized = false;
  Timer? _heartbeatTimer;
  String? _pendingMfaChallengeToken;
  String? _pendingMfaEmail;

  UserModel? get currentUser => _currentUser;
  UserModel? get user => _currentUser;
  bool get isAuthenticated => _currentUser != null;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  bool get isInitialized => _isInitialized;
  String? get pendingMfaChallengeToken => _pendingMfaChallengeToken;
  String? get pendingMfaEmail => _pendingMfaEmail;

  /// Global callback invoked whenever the user session ends (manual logout or auth expiration)
  static VoidCallback? onUserLoggedOut;

  @visibleForTesting
  static bool? isGoogleConfiguredOverride;

  @visibleForTesting
  static Future<String?> Function()? googleIdTokenFetcherOverride;

  @visibleForTesting
  static Future<Map<String, dynamic>> Function(String idToken)?
  googleAuthApiCallerOverride;

  AuthProvider() {
    ApiClient.onAuthenticationLost = _handleAuthLost;
  }

  void _startHeartbeat({bool sendImmediately = false}) {
    _heartbeatTimer?.cancel();
    if (_currentUser == null) return;
    if (sendImmediately) {
      unawaited(AuthApiService.sendHeartbeat());
    }
    _heartbeatTimer = Timer.periodic(const Duration(seconds: 45), (_) {
      if (_currentUser != null) {
        unawaited(AuthApiService.sendHeartbeat());
      } else {
        _stopHeartbeat();
      }
    });
  }

  void _stopHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
  }

  @override
  void dispose() {
    _stopHeartbeat();
    super.dispose();
  }

  void _handleAuthLost() {
    _stopHeartbeat();
    _currentUser = null;
    TokenStorage.clearTokens();
    PreferenceStorage.clearUserCache();
    onUserLoggedOut?.call();
    notifyListeners();
  }

  void clearError() {
    _errorMessage = null;
    notifyListeners();
  }

  void setCurrentUserForTesting(UserModel user) {
    _currentUser = user;
    notifyListeners();
  }

  Future<bool> initializeAuth() async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final hasToken = await TokenStorage.hasAccessToken();
      if (!hasToken) {
        _currentUser = null;
        _isInitialized = true;
        _isLoading = false;
        notifyListeners();
        return false;
      }

      // Fast local session restoration from cache
      final cached = await PreferenceStorage.getUserCache();
      if (cached != null) {
        _currentUser = UserModel.fromJson(cached);
        _isInitialized = true;
        _isLoading = false;
        _startHeartbeat(sendImmediately: true);
        notifyListeners();

        // Background session verification & profile refresh
        unawaited(_verifyProfileInBackground());
        return true;
      }

      // If no cached user exists, verify synchronously with backend (with short timeout)
      try {
        final freshUser = await AuthApiService.getMe().timeout(
          const Duration(seconds: 3),
        );
        _currentUser = freshUser;
        await PreferenceStorage.saveUserCache(freshUser.toJson());
      } on UnauthorizedException {
        await logout();
        return false;
      } catch (_) {
        // Network timeout / offline fallback
      }

      _isInitialized = true;
      _isLoading = false;
      if (_currentUser != null) {
        _startHeartbeat(sendImmediately: true);
      }
      notifyListeners();
      return _currentUser != null;
    } catch (_) {
      _currentUser = null;
      _isInitialized = true;
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  Future<void> _verifyProfileInBackground() async {
    try {
      final freshUser = await AuthApiService.getMe();
      _currentUser = freshUser;
      await PreferenceStorage.saveUserCache(freshUser.toJson());
      notifyListeners();
    } on UnauthorizedException {
      await logout();
    } catch (_) {
      // Offline or network error - keep cached session active
    }
  }

  Future<bool> login({required String email, required String password}) async {
    _isLoading = true;
    _errorMessage = null;
    _pendingMfaChallengeToken = null;
    _pendingMfaEmail = null;
    notifyListeners();

    try {
      if (kDebugMode) {
        debugPrint(
          '[AuthProvider] Attempting login for: ${email.trim().toLowerCase()}',
        );
      }

      final res = await AuthApiService.login(email: email, password: password);

      if (res['mfaRequired'] == true &&
          (res['mfaChallengeToken']?.toString() ?? '').isNotEmpty) {
        _pendingMfaChallengeToken = res['mfaChallengeToken']?.toString();
        _pendingMfaEmail = res['email']?.toString() ?? email.trim().toLowerCase();
        _isLoading = false;
        notifyListeners();
        return false;
      }

      final userJson = res['user'] as Map<String, dynamic>;
      _currentUser = UserModel.fromJson(userJson);
      await PreferenceStorage.saveUserCache(_currentUser!.toJson());

      if (kDebugMode) {
        debugPrint(
          '[AuthProvider] Login successful for user: ${_currentUser?.id}',
        );
      }

      _isLoading = false;
      _startHeartbeat();
      notifyListeners();
      return true;
    } on ApiException catch (e) {
      if (kDebugMode) {
        debugPrint(
          '[AuthProvider] Login API Exception [${e.statusCode}] (${e.errorType}): ${e.message}',
        );
      }
      _errorMessage = e.message;
      _isLoading = false;
      notifyListeners();
      return false;
    } on NetworkException catch (e) {
      if (kDebugMode) {
        debugPrint('[AuthProvider] Login Network Exception: ${e.message}');
      }
      _errorMessage = e.message;
      _isLoading = false;
      notifyListeners();
      return false;
    } catch (e, stack) {
      if (kDebugMode) {
        debugPrint(
          '[AuthProvider] Login Unexpected Exception [${e.runtimeType}]: $e',
        );
        debugPrint('[AuthProvider] Stack trace: $stack');
      }
      _errorMessage = 'Login failed: ${e.toString()}';
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  Future<bool> verifyMfaLogin(String code) async {
    final challengeToken = _pendingMfaChallengeToken;
    if (challengeToken == null || challengeToken.isEmpty) {
      _errorMessage = 'MFA session expired. Please sign in again.';
      notifyListeners();
      return false;
    }

    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final res = await AuthApiService.verifyTotpLogin(
        mfaChallengeToken: challengeToken,
        code: code,
      );
      final userJson = res['user'] as Map<String, dynamic>;
      _currentUser = UserModel.fromJson(userJson);
      await PreferenceStorage.saveUserCache(_currentUser!.toJson());
      _pendingMfaChallengeToken = null;
      _pendingMfaEmail = null;
      _isLoading = false;
      _startHeartbeat();
      notifyListeners();
      return true;
    } on ApiException catch (e) {
      _errorMessage = e.message;
      _isLoading = false;
      notifyListeners();
      return false;
    } on NetworkException catch (e) {
      _errorMessage = e.message;
      _isLoading = false;
      notifyListeners();
      return false;
    } catch (e) {
      _errorMessage = 'MFA verification failed: $e';
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  Future<bool> signInWithGoogle() async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final isConfigured =
          isGoogleConfiguredOverride ?? ApiConfig.isGoogleSignInConfigured;
      if (!isConfigured) {
        if (kDebugMode) {
          debugPrint(
            '[AuthProvider] Google Sign-In not configured: GOOGLE_WEB_CLIENT_ID is empty.',
          );
        }
        _errorMessage = 'Google Sign-In is not configured. Please build the app with --dart-define=GOOGLE_WEB_CLIENT_ID="your_client_id.apps.googleusercontent.com"';
        _isLoading = false;
        notifyListeners();
        return false;
      }

      final String? idToken;
      if (googleIdTokenFetcherOverride != null) {
        idToken = await googleIdTokenFetcherOverride!();
        if (idToken == null) {
          if (kDebugMode) {
            debugPrint('[AuthProvider] Google Sign-In cancelled by user.');
          }
          _isLoading = false;
          notifyListeners();
          return false;
        }
      } else {
        final googleSignIn = GoogleSignIn(
          serverClientId: ApiConfig.googleWebClientId,
          scopes: const ['email', 'profile'],
        );

        final GoogleSignInAccount? account = await googleSignIn.signIn();
        if (account == null) {
          // User cancelled account selection
          if (kDebugMode) {
            debugPrint('[AuthProvider] Google Sign-In cancelled by user.');
          }
          _isLoading = false;
          notifyListeners();
          return false;
        }

        final GoogleSignInAuthentication auth = await account.authentication;
        idToken = auth.idToken;
      }

      if (idToken == null || idToken.isEmpty) {
        _errorMessage = 'Google authentication failed: No ID token returned. Ensure serverClientId matches your Web Application Client ID.';
        _isLoading = false;
        notifyListeners();
        return false;
      }

      final res = googleAuthApiCallerOverride != null
          ? await googleAuthApiCallerOverride!(idToken)
          : await AuthApiService.googleAuth(idToken: idToken);

      final userJson = res['user'] as Map<String, dynamic>;
      _currentUser = UserModel.fromJson(userJson);
      await PreferenceStorage.saveUserCache(_currentUser!.toJson());

      _isLoading = false;
      _startHeartbeat();
      notifyListeners();
      return true;
    } on PlatformException catch (e) {
      final details = '${e.code} ${e.message ?? ''}';
      if (e.code == 'sign_in_canceled' ||
          RegExp(r':\s*12501\b').hasMatch(details)) {
        if (kDebugMode) {
          debugPrint('[AuthProvider] Google Sign-In cancelled by user.');
        }
        _errorMessage = null;
      } else if (e.code == 'network_error' ||
          RegExp(r':\s*7\b').hasMatch(details)) {
        _errorMessage = 'Network error during Google Sign-In. Please check your internet connection and try again.';
      } else if (RegExp(r':\s*10\b').hasMatch(details) ||
          details.contains('DEVELOPER_ERROR')) {
        _errorMessage = 'Google Sign-In configuration error (Code 10). Register Android OAuth Client ID for com.jmvertex.vertexdoxs with the release SHA-1 fingerprint in Google Cloud Console.';
      } else if (RegExp(r':\s*12500\b').hasMatch(details)) {
        _errorMessage = 'Google Sign-In failed (Code 12500). Please update Google Play Services or verify the OAuth consent screen.';
      } else {
        _errorMessage = 'Google Sign-In failed: ${e.message ?? e.code}';
      }
      _isLoading = false;
      notifyListeners();
      return false;
    } on ApiException catch (e) {
      if (kDebugMode) {
        debugPrint(
          '[AuthProvider] Google Sign-In API Exception [${e.statusCode}]: ${e.message}',
        );
      }
      _errorMessage = e.message;
      _isLoading = false;
      notifyListeners();
      return false;
    } on NetworkException catch (e) {
      if (kDebugMode) {
        debugPrint(
          '[AuthProvider] Google Sign-In Network Exception: ${e.message}',
        );
      }
      _errorMessage = e.message;
      _isLoading = false;
      notifyListeners();
      return false;
    } catch (e, stack) {
      if (kDebugMode) {
        debugPrint('[AuthProvider] Google Sign-In Unexpected Exception: $e');
        debugPrint('[AuthProvider] Stack trace: $stack');
      }
      _errorMessage = 'Google Sign-In failed: ${e.toString()}';
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  Future<bool> sendRegistrationEmailOtp(String email) async {
    _errorMessage = null;
    try {
      await AuthApiService.sendRegistrationEmailOtp(email: email);
      return true;
    } on ApiException catch (e) {
      _errorMessage = e.message;
      notifyListeners();
      return false;
    } on NetworkException catch (e) {
      _errorMessage = e.message;
      notifyListeners();
      return false;
    } catch (e) {
      _errorMessage = 'Failed to send verification code: $e';
      notifyListeners();
      return false;
    }
  }

  Future<String?> verifyRegistrationEmailOtp({
    required String email,
    required String otp,
  }) async {
    _errorMessage = null;
    try {
      final res = await AuthApiService.verifyRegistrationEmailOtp(
        email: email,
        otp: otp,
      );
      final ticket = res['verificationTicket']?.toString() ?? '';
      if (ticket.isEmpty) {
        _errorMessage = 'Verification failed: missing verification ticket.';
        notifyListeners();
        return null;
      }
      return ticket;
    } on ApiException catch (e) {
      _errorMessage = e.message;
      notifyListeners();
      return null;
    } on NetworkException catch (e) {
      _errorMessage = e.message;
      notifyListeners();
      return null;
    } catch (e) {
      _errorMessage = 'Failed to verify code: $e';
      notifyListeners();
      return null;
    }
  }

  Future<bool> register({
    required String email,
    required String password,
    String? fullName,
    required String verificationTicket,
    required bool termsAccepted,
    required bool privacyNoticeAcknowledged,
    String? termsVersion,
    String? privacyPolicyVersion,
    bool cloudAiConsent = false,
    bool marketingOptIn = false,
  }) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      if (kDebugMode) {
        debugPrint(
          '[AuthProvider] Attempting registration for: ${email.trim().toLowerCase()}',
        );
      }

      final res = await AuthApiService.register(
        email: email,
        password: password,
        fullName: fullName,
        verificationTicket: verificationTicket,
        termsAccepted: termsAccepted,
        privacyNoticeAcknowledged: privacyNoticeAcknowledged,
        termsVersion: termsVersion,
        privacyPolicyVersion: privacyPolicyVersion,
        cloudAiConsent: cloudAiConsent,
        marketingOptIn: marketingOptIn,
      );

      final accessToken = res['accessToken']?.toString() ?? '';
      final refreshToken = res['refreshToken']?.toString() ?? '';

      if (accessToken.isNotEmpty &&
          refreshToken.isNotEmpty &&
          res['user'] is Map) {
        await TokenStorage.saveTokens(
          accessToken: accessToken,
          refreshToken: refreshToken,
        );
        final userJson = res['user'] as Map<String, dynamic>;
        _currentUser = UserModel.fromJson(userJson);
        await PreferenceStorage.saveUserCache(_currentUser!.toJson());
        _isLoading = false;
        _startHeartbeat();
        notifyListeners();
        return true;
      }

      if (kDebugMode) {
        debugPrint('[AuthProvider] Registration succeeded. Auto-logging in...');
      }

      // Auto login after registration
      return await login(email: email, password: password);
    } on ApiException catch (e) {
      if (kDebugMode) {
        debugPrint(
          '[AuthProvider] Registration API Exception [${e.statusCode}] (${e.errorType}): ${e.message}',
        );
      }
      _errorMessage = e.message;
      _isLoading = false;
      notifyListeners();
      return false;
    } on NetworkException catch (e) {
      if (kDebugMode) {
        debugPrint(
          '[AuthProvider] Registration Network Exception: ${e.message}',
        );
      }
      _errorMessage = e.message;
      _isLoading = false;
      notifyListeners();
      return false;
    } catch (e, stack) {
      if (kDebugMode) {
        debugPrint(
          '[AuthProvider] Registration Unexpected Exception [${e.runtimeType}]: $e',
        );
        debugPrint('[AuthProvider] Stack trace: $stack');
      }
      _errorMessage = 'Registration could not be completed: ${e.toString()}';
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  Future<void> logout() async {
    _stopHeartbeat();
    _isLoading = true;
    notifyListeners();

    try {
      await AuthApiService.logout();
    } catch (_) {}

    try {
      if (ApiConfig.isGoogleSignInConfigured) {
        final googleSignIn = GoogleSignIn();
        await googleSignIn.signOut();
      }
    } catch (_) {}

    await TokenStorage.clearTokens();
    await PreferenceStorage.clearUserCache();
    _currentUser = null;
    _isLoading = false;
    onUserLoggedOut?.call();
    notifyListeners();
  }

  Future<Map<String, dynamic>?> forgotPassword({required String email}) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final res = await AuthApiService.forgotPassword(email: email);
      _isLoading = false;
      notifyListeners();
      return res;
    } on ApiException catch (e) {
      _errorMessage = e.message;
      _isLoading = false;
      notifyListeners();
      return null;
    } on NetworkException catch (e) {
      _errorMessage = e.message;
      _isLoading = false;
      notifyListeners();
      return null;
    } catch (e) {
      _errorMessage = 'Password reset request failed: ${e.toString()}';
      _isLoading = false;
      notifyListeners();
      return null;
    }
  }

  Future<String?> verifyResetOtp({
    required String email,
    required String otp,
  }) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final res = await AuthApiService.verifyResetOtp(email: email, otp: otp);
      final resetToken = res['resetToken']?.toString() ?? '';
      _isLoading = false;
      if (resetToken.isEmpty) {
        _errorMessage = 'Invalid server response during OTP verification.';
        notifyListeners();
        return null;
      }
      notifyListeners();
      return resetToken;
    } on ApiException catch (e) {
      _errorMessage = e.message;
      _isLoading = false;
      notifyListeners();
      return null;
    } on NetworkException catch (e) {
      _errorMessage = e.message;
      _isLoading = false;
      notifyListeners();
      return null;
    } catch (e) {
      _errorMessage = 'OTP verification failed: ${e.toString()}';
      _isLoading = false;
      notifyListeners();
      return null;
    }
  }

  Future<bool> resetPassword({
    required String resetToken,
    required String newPassword,
  }) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      await AuthApiService.resetPassword(
        resetToken: resetToken,
        newPassword: newPassword,
      );
      _isLoading = false;
      notifyListeners();
      return true;
    } on ApiException catch (e) {
      _errorMessage = e.message;
      _isLoading = false;
      notifyListeners();
      return false;
    } on NetworkException catch (e) {
      _errorMessage = e.message;
      _isLoading = false;
      notifyListeners();
      return false;
    } catch (e) {
      _errorMessage = 'Password reset failed: ${e.toString()}';
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  Future<void> updateLocalProfileName(String newName) async {
    await updateLocalProfile(fullName: newName.trim());
  }

  Future<void> updateLocalProfile({
    String? fullName,
    String? phoneNumber,
    bool clearPhoneNumber = false,
    String? avatarUrl,
    bool clearAvatarUrl = false,
  }) async {
    if (_currentUser == null) return;
    _currentUser = _currentUser!.copyWith(
      fullName: fullName?.trim(),
      phoneNumber: phoneNumber?.trim(),
      clearPhoneNumber: clearPhoneNumber,
      avatarUrl: avatarUrl,
      clearAvatarUrl: clearAvatarUrl,
    );
    await PreferenceStorage.saveUserCache(_currentUser!.toJson());
    notifyListeners();
  }

  Future<bool> updateCloudAiConsent(bool consent) async {
    try {
      final res = await AuthApiService.updateCloudAiConsent(consent);
      final data = res['data'] as Map<String, dynamic>? ?? res;
      final bool newConsent = data['cloudAiConsent'] == true;
      final DateTime? consentAt = data['cloudAiConsentAt'] != null
          ? DateTime.tryParse(data['cloudAiConsentAt'].toString())
          : (newConsent ? DateTime.now() : null);

      if (_currentUser != null) {
        _currentUser = _currentUser!.copyWith(
          cloudAiConsent: newConsent,
          cloudAiConsentAt: consentAt,
        );
        await PreferenceStorage.saveUserCache(_currentUser!.toJson());
        notifyListeners();
      }
      return true;
    } on ApiException catch (e) {
      _errorMessage = e.message;
      notifyListeners();
      return false;
    } catch (e) {
      _errorMessage = 'Failed to update Cloud AI consent: $e';
      notifyListeners();
      return false;
    }
  }

  Future<void> refreshProfile() async {
    if (!isAuthenticated) return;
    try {
      final user = await AuthApiService.getMe();
      _currentUser = user;
      await PreferenceStorage.saveUserCache(user.toJson());
      notifyListeners();
    } catch (_) {}
  }
}
