import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Service managing biometric hardware authentication (Fingerprint / Face ID)
/// and app lock state.
class BiometricService {
  static final LocalAuthentication _auth = LocalAuthentication();
  static const String _keyBiometricEnabled = 'vertex_biometric_lock_enabled';

  static bool _isAppLocked = false;
  static bool get isAppLocked => _isAppLocked;

  /// Sets whether the in-memory app vault is currently locked
  static void setAppLocked(bool locked) {
    _isAppLocked = locked;
  }

  /// Checks if the physical device has biometric hardware and enrolled credentials.
  static Future<bool> isBiometricsAvailable() async {
    try {
      final bool canAuthenticateWithBiometrics = await _auth.canCheckBiometrics;
      final bool canAuthenticate =
          canAuthenticateWithBiometrics || await _auth.isDeviceSupported();
      return canAuthenticate;
    } on PlatformException catch (e) {
      if (kDebugMode) {
        debugPrint('[BiometricService] Availability check failed: $e');
      }
      return false;
    }
  }

  /// Returns the specific enrolled biometric types on this device
  static Future<List<BiometricType>> getAvailableBiometrics() async {
    try {
      return await _auth.getAvailableBiometrics();
    } on PlatformException catch (e) {
      if (kDebugMode) {
        debugPrint('[BiometricService] Enrolled biometrics query failed: $e');
      }
      return [];
    }
  }

  /// Prompts the user with native OS biometric dialog to authenticate.
  static Future<bool> authenticate({
    String reason = 'Authenticate to access your secure Vertex Docs Vault',
  }) async {
    try {
      final isAvailable = await isBiometricsAvailable();
      if (!isAvailable) return false;

      final bool didAuthenticate = await _auth.authenticate(
        localizedReason: reason,
        biometricOnly: false,
        persistAcrossBackgrounding: true,
      );

      if (didAuthenticate) {
        _isAppLocked = false;
      }
      return didAuthenticate;
    } on PlatformException catch (e) {
      if (kDebugMode) {
        debugPrint('[BiometricService] Authentication failed: $e');
      }
      return false;
    }
  }

  /// Returns whether user has enabled biometric app lock in settings
  static Future<bool> isBiometricLockEnabled() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_keyBiometricEnabled) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Enables or disables biometric app lock in persistent storage
  static Future<bool> setBiometricLockEnabled(bool enabled) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return await prefs.setBool(_keyBiometricEnabled, enabled);
    } catch (_) {
      return false;
    }
  }

  /// Human-readable label for the primary biometric type
  static Future<String> getBiometricLabel() async {
    final types = await getAvailableBiometrics();
    if (types.contains(BiometricType.face)) {
      return 'Face ID / Face Unlock';
    } else if (types.contains(BiometricType.fingerprint)) {
      return 'Fingerprint';
    } else if (types.contains(BiometricType.iris)) {
      return 'Iris';
    }
    return 'Biometric Lock';
  }
}
