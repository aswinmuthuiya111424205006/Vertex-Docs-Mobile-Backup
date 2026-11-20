import 'dart:async';

import 'package:flutter/foundation.dart';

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

  UserModel? get currentUser => _currentUser;
  UserModel? get user => _currentUser;
  bool get isAuthenticated => _currentUser != null;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  bool get isInitialized => _isInitialized;

  /// Global callback invoked whenever the user session ends (manual logout or auth expiration)
  static VoidCallback? onUserLoggedOut;

  AuthProvider() {
    ApiClient.onAuthenticationLost = _handleAuthLost;
  }

  void _handleAuthLost() {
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
    notifyListeners();

    try {
      if (kDebugMode) {
        debugPrint(
          '[AuthProvider] Attempting login for: ${email.trim().toLowerCase()}',
        );
      }

      final res = await AuthApiService.login(email: email, password: password);

      final userJson = res['user'] as Map<String, dynamic>;
      _currentUser = UserModel.fromJson(userJson);
      await PreferenceStorage.saveUserCache(_currentUser!.toJson());

      if (kDebugMode) {
        debugPrint('[AuthProvider] Login successful for user: ${_currentUser?.id}');
      }

      _isLoading = false;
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

  Future<bool> register({
    required String email,
    required String password,
    String? fullName,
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
      );

      final accessToken = res['accessToken']?.toString() ?? '';
      final refreshToken = res['refreshToken']?.toString() ?? '';

      if (accessToken.isNotEmpty && refreshToken.isNotEmpty && res['user'] is Map) {
        await TokenStorage.saveTokens(
          accessToken: accessToken,
          refreshToken: refreshToken,
        );
        final userJson = res['user'] as Map<String, dynamic>;
        _currentUser = UserModel.fromJson(userJson);
        await PreferenceStorage.saveUserCache(_currentUser!.toJson());
        _isLoading = false;
        notifyListeners();
        return true;
      }

      if (kDebugMode) {
        debugPrint(
          '[AuthProvider] Registration succeeded. Auto-logging in...',
        );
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
        debugPrint('[AuthProvider] Registration Network Exception: ${e.message}');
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
    _isLoading = true;
    notifyListeners();

    try {
      await AuthApiService.logout();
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

  Future<bool> resetPassword({
    required String email,
    required String token,
    required String newPassword,
  }) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      await AuthApiService.resetPassword(
        email: email,
        token: token,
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
    if (_currentUser == null) return;
    _currentUser = UserModel(
      id: _currentUser!.id,
      email: _currentUser!.email,
      fullName: newName.trim(),
      role: _currentUser!.role,
      isActive: _currentUser!.isActive,
      createdAt: _currentUser!.createdAt,
    );
    await PreferenceStorage.saveUserCache(_currentUser!.toJson());
    notifyListeners();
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
