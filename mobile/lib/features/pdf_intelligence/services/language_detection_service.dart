import 'dart:math';

import '../models/ocr_models.dart';

class LanguageDetectionService {
  /// Evaluates an extracted text sample and returns detected single or mixed languages.
  static LanguageDetectionResult detectFromText(String sample) {
    final text = sample.trim();
    if (text.isEmpty || text.length < 15) {
      return const LanguageDetectionResult(
        detectedLanguages: [OcrLanguage.english],
        confidence: 0.30,
        isMixedLanguage: false,
        detectedSample: '',
        message: 'Insufficient text detected for high-confidence language detection. Defaulting to English.',
        isLowConfidence: true,
      );
    }

    int tamilChars = 0;
    int devanagariChars = 0;
    int teluguChars = 0;
    int malayalamChars = 0;
    int latinChars = 0;
    int totalLetters = 0;

    for (final rune in text.runes) {
      if (rune >= 0x0B80 && rune <= 0x0BFF) {
        tamilChars++;
        totalLetters++;
      } else if (rune >= 0x0900 && rune <= 0x097F) {
        devanagariChars++;
        totalLetters++;
      } else if (rune >= 0x0C00 && rune <= 0x0C7F) {
        teluguChars++;
        totalLetters++;
      } else if (rune >= 0x0D00 && rune <= 0x0D7F) {
        malayalamChars++;
        totalLetters++;
      } else if ((rune >= 0x0041 && rune <= 0x005A) ||
          (rune >= 0x0061 && rune <= 0x007A) ||
          (rune >= 0x00C0 && rune <= 0x024F)) {
        latinChars++;
        totalLetters++;
      }
    }

    if (totalLetters == 0) {
      return const LanguageDetectionResult(
        detectedLanguages: [OcrLanguage.english],
        confidence: 0.35,
        isMixedLanguage: false,
        detectedSample: '',
        message:
            'No recognizable alphabetic script found. Defaulting to English.',
        isLowConfidence: true,
      );
    }

    final double tamilRatio = tamilChars / totalLetters;
    final double devanagariRatio = devanagariChars / totalLetters;
    final double teluguRatio = teluguChars / totalLetters;
    final double malayalamRatio = malayalamChars / totalLetters;
    final double latinRatio = latinChars / totalLetters;

    final detected = <OcrLanguage>[];

    // Check Indic scripts
    if (tamilRatio >= 0.05) detected.add(OcrLanguage.tamil);
    if (devanagariRatio >= 0.05) detected.add(OcrLanguage.hindi);
    if (teluguRatio >= 0.05) detected.add(OcrLanguage.telugu);
    if (malayalamRatio >= 0.05) detected.add(OcrLanguage.malayalam);

    // If Latin script is present, identify European language (English, Spanish, French, German)
    if (latinRatio >= 0.05 || detected.isEmpty) {
      final latinLang = _identifyLatinLanguage(text);
      if (!detected.contains(latinLang)) {
        detected.insert(0, latinLang);
      }
    }

    final bool isMixed = detected.length > 1;
    final double confidence = isMixed
        ? min(0.98, max(0.70, (tamilRatio + devanagariRatio + latinRatio)))
        : min(0.99, max(0.75, (latinRatio > 0.8 ? 0.95 : 0.88)));

    final previewSample = text.length > 120
        ? '${text.substring(0, 120)}...'
        : text;

    String msg;
    if (isMixed) {
      msg =
          'Mixed languages detected: ${detected.map((l) => l.name).join(' + ')} (${(confidence * 100).toInt()}% confidence).';
    } else {
      msg =
          'Primary language detected: ${detected.first.name} (${(confidence * 100).toInt()}% confidence).';
    }

    return LanguageDetectionResult(
      detectedLanguages: detected,
      confidence: confidence,
      isMixedLanguage: isMixed,
      detectedSample: previewSample,
      message: msg,
      isLowConfidence: confidence < 0.60,
    );
  }

  static OcrLanguage _identifyLatinLanguage(String text) {
    final lower = text.toLowerCase();
    final words = lower
        .split(RegExp(r'[^a-zà-ÿ]+'))
        .where((w) => w.length > 1)
        .toList();

    int enScore = 0;
    int esScore = 0;
    int frScore = 0;
    int deScore = 0;

    for (final w in words) {
      if (_enStopwords.contains(w)) enScore += 2;
      if (_esStopwords.contains(w)) esScore += 2;
      if (_frStopwords.contains(w)) frScore += 2;
      if (_deStopwords.contains(w)) deScore += 2;
    }

    final maxScore = [enScore, esScore, frScore, deScore].reduce(max);
    if (maxScore == 0) return OcrLanguage.english;

    if (maxScore == deScore) return OcrLanguage.german;
    if (maxScore == frScore) return OcrLanguage.french;
    if (maxScore == esScore) return OcrLanguage.spanish;
    return OcrLanguage.english;
  }

  static const _enStopwords = {
    'the',
    'and',
    'is',
    'in',
    'to',
    'of',
    'for',
    'with',
    'that',
    'this',
    'on',
    'at',
    'from',
    'by',
    'as',
    'are',
  };

  static const _esStopwords = {
    'el',
    'la',
    'de',
    'que',
    'en',
    'los',
    'del',
    'las',
    'por',
    'un',
    'para',
    'con',
    'no',
    'una',
    'su',
    'al',
  };

  static const _frStopwords = {
    'le',
    'de',
    'un',
    'à',
    'être',
    'et',
    'en',
    'avoir',
    'que',
    'pour',
    'dans',
    'ce',
    'il',
    'qui',
    'ne',
    'sur',
  };

  static const _deStopwords = {
    'der',
    'die',
    'und',
    'in',
    'den',
    'von',
    'zu',
    'das',
    'mit',
    'sich',
    'des',
    'auf',
    'für',
    'ist',
    'im',
    'dem',
  };
}
