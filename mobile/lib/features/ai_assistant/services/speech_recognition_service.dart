import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

enum VoiceRecordingState { idle, initializing, listening, processing, error }

class SpeechRecognitionService {
  static final SpeechRecognitionService _instance =
      SpeechRecognitionService._internal();
  factory SpeechRecognitionService() => _instance;
  SpeechRecognitionService._internal();

  final SpeechToText _speechToText = SpeechToText();

  bool _isInitialized = false;
  bool _isAvailable = false;
  VoiceRecordingState _state = VoiceRecordingState.idle;

  DateTime? _recordingStartTime;
  int _lastRecordingDurationSeconds = 0;
  String _selectedLocaleId = 'en_US';
  List<LocaleName> _availableLocales = [];

  // Getters
  bool get isInitialized => _isInitialized;
  bool get isAvailable => _isAvailable;
  bool get isListening => _speechToText.isListening;
  VoiceRecordingState get state => _state;
  int get lastRecordingDurationSeconds => _lastRecordingDurationSeconds;
  String get selectedLocaleId => _selectedLocaleId;
  List<LocaleName> get availableLocales => _availableLocales;

  /// Sets the recognition locale (e.g., 'en_US', 'en_IN', 'ta_IN')
  void setLocale(String localeId) {
    _selectedLocaleId = localeId;
  }

  /// Initializes the speech recognition engine and checks availability
  Future<bool> initialize({
    Function(String status)? onStatus,
    Function(String error)? onError,
  }) async {
    if (_isInitialized && _isAvailable) {
      return true;
    }

    try {
      _state = VoiceRecordingState.initializing;
      _isAvailable = await _speechToText.initialize(
        onError: (SpeechRecognitionError error) {
          if (kDebugMode) {
            debugPrint(
              '[SpeechToText] Error: ${error.errorMsg} (${error.permanent})',
            );
          }
          _state = VoiceRecordingState.error;
          onError?.call(error.errorMsg);
        },
        onStatus: (String status) {
          if (kDebugMode) {
            debugPrint('[SpeechToText] Status: $status');
          }
          if (status == 'notListening' || status == 'done') {
            _state = VoiceRecordingState.idle;
          } else if (status == 'listening') {
            _state = VoiceRecordingState.listening;
          }
          onStatus?.call(status);
        },
        debugLogging: kDebugMode,
      );

      _isInitialized = true;

      if (_isAvailable) {
        try {
          _availableLocales = await _speechToText.locales();
          // Pick best matching locale among available
          final systemLocale = await _speechToText.systemLocale();
          if (systemLocale != null && systemLocale.localeId.isNotEmpty) {
            _selectedLocaleId = systemLocale.localeId;
          }
        } catch (e) {
          if (kDebugMode) {
            debugPrint('[SpeechToText] Could not fetch locales: $e');
          }
        }
      }

      _state = VoiceRecordingState.idle;
      return _isAvailable;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[SpeechToText] Initialization exception: $e');
      }
      _isInitialized = true;
      _isAvailable = false;
      _state = VoiceRecordingState.error;
      onError?.call('Speech recognition initialization failed: $e');
      return false;
    }
  }

  /// Request microphone permission explicitly on demand
  Future<bool> requestMicrophonePermission() async {
    final status = await Permission.microphone.status;
    if (status.isGranted) {
      return true;
    }

    final result = await Permission.microphone.request();
    return result.isGranted;
  }

  /// Starts listening for speech, returning true if listening started successfully
  Future<bool> startListening({
    required Function(String recognizedWords, bool isFinal) onResult,
    Function(String status)? onStatus,
    Function(String error)? onError,
    String? localeId,
  }) async {
    // 1. Explicitly request permission
    final hasPermission = await requestMicrophonePermission();
    if (!hasPermission) {
      onError?.call(
        'Microphone permission was denied. Please allow microphone access to use voice input.',
      );
      return false;
    }

    // 2. Ensure engine is initialized
    if (!_isInitialized || !_isAvailable) {
      final initSuccess = await initialize(
        onStatus: onStatus,
        onError: onError,
      );
      if (!initSuccess) {
        onError?.call(
          'Speech recognition is not available on this device. Please type your message.',
        );
        return false;
      }
    }

    // 3. Stop any existing session
    if (_speechToText.isListening) {
      await _speechToText.stop();
    }

    final targetLocale = localeId ?? _selectedLocaleId;
    _recordingStartTime = DateTime.now();
    _lastRecordingDurationSeconds = 0;
    _state = VoiceRecordingState.listening;

    try {
      await _speechToText.listen(
        onResult: (SpeechRecognitionResult result) {
          onResult(result.recognizedWords, result.finalResult);
        },
        listenOptions: SpeechListenOptions(
          listenMode: ListenMode.dictation,
          cancelOnError: false,
          partialResults: true,
          listenFor: const Duration(minutes: 5),
          pauseFor: const Duration(seconds: 4),
          localeId: targetLocale,
        ),
      );
      return true;
    } catch (e) {
      _state = VoiceRecordingState.error;
      onError?.call('Could not start voice recognition: $e');
      return false;
    }
  }

  /// Stops listening, calculates duration consumed, and finalizes recognition
  Future<int> stopListening() async {
    if (_recordingStartTime != null) {
      final elapsed = DateTime.now().difference(_recordingStartTime!).inSeconds;
      _lastRecordingDurationSeconds = elapsed < 1 ? 1 : elapsed;
    } else {
      _lastRecordingDurationSeconds = 0;
    }

    _recordingStartTime = null;
    _state = VoiceRecordingState.idle;

    if (_speechToText.isListening) {
      await _speechToText.stop();
    }

    return _lastRecordingDurationSeconds;
  }

  /// Cancels listening and discards recording duration
  Future<void> cancelListening() async {
    _recordingStartTime = null;
    _lastRecordingDurationSeconds = 0;
    _state = VoiceRecordingState.idle;

    if (_speechToText.isListening) {
      await _speechToText.cancel();
    }
  }
}
