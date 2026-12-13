import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';

enum TtsState { playing, stopped, paused, continued }

/// Centralized Text-to-Speech (TTS) Service for JM Doxs AI Assistant
///
/// Handles audio playback of AI responses with:
/// - Play, Pause, Resume, Stop, Replay
/// - Dynamic speech rate (0.5x to 2.0x)
/// - Language and pitch customization
/// - Auto-teardown when navigating away from conversations
class TextToSpeechService {
  static final TextToSpeechService _instance = TextToSpeechService._internal();
  factory TextToSpeechService() => _instance;
  TextToSpeechService._internal();

  final FlutterTts _flutterTts = FlutterTts();
  TtsState _state = TtsState.stopped;
  String? _currentlyReadingMessageId;
  String? _lastSpokenText;
  double _speechRate = 0.5; // FlutterTts default normal speed is ~0.5
  double _pitch = 1.0;
  final String _language = 'en-US';

  // Streams for reactive UI updates
  final StreamController<TtsState> _stateController =
      StreamController<TtsState>.broadcast();
  Stream<TtsState> get stateStream => _stateController.stream;

  final StreamController<String?> _messageIdController =
      StreamController<String?>.broadcast();
  Stream<String?> get messageIdStream => _messageIdController.stream;

  TtsState get state => _state;
  bool get isPlaying => _state == TtsState.playing;
  bool get isPaused => _state == TtsState.paused;
  String? get currentlyReadingMessageId => _currentlyReadingMessageId;
  double get speechRate => _speechRate;
  double get pitch => _pitch;

  bool _initialized = false;

  Future<void> initialize() async {
    if (_initialized) return;

    try {
      await _flutterTts.setLanguage(_language);
      await _flutterTts.setSpeechRate(_speechRate);
      await _flutterTts.setVolume(1.0);
      await _flutterTts.setPitch(_pitch);

      _flutterTts.setStartHandler(() {
        _state = TtsState.playing;
        _stateController.add(_state);
      });

      _flutterTts.setCompletionHandler(() {
        _state = TtsState.stopped;
        _currentlyReadingMessageId = null;
        _stateController.add(_state);
        _messageIdController.add(null);
      });

      _flutterTts.setCancelHandler(() {
        _state = TtsState.stopped;
        _currentlyReadingMessageId = null;
        _stateController.add(_state);
        _messageIdController.add(null);
      });

      _flutterTts.setPauseHandler(() {
        _state = TtsState.paused;
        _stateController.add(_state);
      });

      _flutterTts.setContinueHandler(() {
        _state = TtsState.continued;
        _stateController.add(_state);
      });

      _flutterTts.setErrorHandler((msg) {
        if (kDebugMode) {
          debugPrint('[FlutterTts] Error: $msg');
        }
        _state = TtsState.stopped;
        _currentlyReadingMessageId = null;
        _stateController.add(_state);
        _messageIdController.add(null);
      });

      _initialized = true;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[FlutterTts] Initialization error: $e');
      }
    }
  }

  /// Speaks the provided text and associates it with a message ID
  Future<void> speak(String text, {String? messageId}) async {
    if (!_initialized) {
      await initialize();
    }

    if (isPlaying && _currentlyReadingMessageId == messageId) {
      await pause();
      return;
    }

    if (isPaused && _currentlyReadingMessageId == messageId) {
      await resume();
      return;
    }

    // If already playing another message, stop it first
    if (isPlaying || isPaused) {
      await stop();
    }

    _lastSpokenText = text;
    _currentlyReadingMessageId = messageId;
    _messageIdController.add(_currentlyReadingMessageId);

    // Strip Markdown symbols for natural audio speech
    final cleanText = _stripMarkdown(text);
    if (cleanText.isEmpty) return;

    await _flutterTts.speak(cleanText);
  }

  /// Pauses active playback
  Future<void> pause() async {
    if (_state == TtsState.playing) {
      await _flutterTts.pause();
      _state = TtsState.paused;
      _stateController.add(_state);
    }
  }

  /// Resumes paused playback
  Future<void> resume() async {
    if (_state == TtsState.paused) {
      _state = TtsState.playing;
      _stateController.add(_state);
      if (_lastSpokenText != null) {
        await _flutterTts.speak(_stripMarkdown(_lastSpokenText!));
      }
    }
  }

  /// Stops audio playback completely
  Future<void> stop() async {
    await _flutterTts.stop();
    _state = TtsState.stopped;
    _currentlyReadingMessageId = null;
    _stateController.add(_state);
    _messageIdController.add(null);
  }

  /// Adjusts speech rate (0.25 to 1.0 in FlutterTts scale, maps to 0.5x - 2.0x normal)
  Future<void> setRate(double rate) async {
    _speechRate = rate.clamp(0.2, 1.0);
    await _flutterTts.setSpeechRate(_speechRate);
  }

  /// Adjusts pitch (0.5 to 2.0)
  Future<void> setPitch(double pitch) async {
    _pitch = pitch.clamp(0.5, 2.0);
    await _flutterTts.setPitch(_pitch);
  }

  /// Strips markdown headings, bolding, code fences, and links for clear voice output
  String _stripMarkdown(String text) {
    var result = text;
    // Remove code blocks
    result = result.replaceAll(
      RegExp(r'```[\s\S]*?```'),
      ' Code snippet omitted. ',
    );
    // Remove inline code
    result = result.replaceAll(RegExp(r'`([^`]+)`'), r'$1');
    // Remove image tags
    result = result.replaceAll(RegExp(r'!\[.*?\]\(.*?\)'), '');
    // Remove markdown links [text](url) -> text
    result = result.replaceAll(RegExp(r'\[([^\]]+)\]\([^\)]+\)'), r'$1');
    // Remove bold and italics
    result = result.replaceAll(RegExp(r'[*_]{1,3}(.*?)[*_]{1,3}'), r'$1');
    // Remove headers (# Header)
    result = result.replaceAll(RegExp(r'^#{1,6}\s+', multiLine: true), '');
    // Remove blockquotes (> quote)
    result = result.replaceAll(RegExp(r'^>\s+', multiLine: true), '');
    // Remove bullet points
    result = result.replaceAll(RegExp(r'^[*\-+]\s+', multiLine: true), '');
    // Condense whitespaces
    result = result.replaceAll(RegExp(r'\s+'), ' ').trim();
    return result;
  }

  void dispose() {
    stop();
  }
}
