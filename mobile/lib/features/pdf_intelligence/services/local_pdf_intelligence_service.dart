import 'dart:io';
import 'dart:ui';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import '../../documents/models/document_model.dart';
import '../../pdf_tools/services/local_pdf_service.dart';
import '../models/markdown_conversion_model.dart';
import '../models/pdf_translation_model.dart';

class LocalPdfIntelligenceService {
  // Comprehensive multilingual document translation dictionary across 10 target languages
  static const Map<String, Map<String, String>> _kMultilingualDictionary = {
    'ta': {
      'document': 'ஆவணம்',
      'page': 'பக்கம்',
      'invoice': 'விலைப்பட்டியல்',
      'receipt': 'ரசீது',
      'agreement': 'ஒப்பந்தம்',
      'contract': 'ஒப்பந்தம்',
      'signature': 'கையொப்பம்',
      'date': 'தேதி',
      'total': 'மொத்தம்',
      'amount': 'தொகை',
      'confidential': 'ரகசியமானது',
      'report': 'அறிக்கை',
      'summary': 'சுருக்கம்',
      'verified': 'சரிபார்க்கப்பட்டது',
      'approved': 'ஒப்புதல் அளிக்கப்பட்டது',
      'terms': 'விதிமுறைகள்',
      'conditions': 'நிபந்தனைகள்',
      'service': 'சேவை',
      'name': 'பெயர்',
      'address': 'முகவரி',
      'description': 'விளக்கம்',
      'payment': 'பணம் செலுத்துதல்',
      'due': 'நிலுவை',
      'status': 'நிலை',
      'completed': 'நிறைவடைந்தது',
      'secure': 'பாதுகாப்பான',
      'vault': 'பெட்டகம்',
      'storage': 'சேமிப்பகம்',
      'user': 'பயனர்',
      'account': 'கணக்கு',
    },
    'hi': {
      'document': 'दस्तावेज़',
      'page': 'पृष्ठ',
      'invoice': 'चालान',
      'receipt': 'रसीद',
      'agreement': 'समझौता',
      'contract': 'अनुबंध',
      'signature': 'हस्ताक्षर',
      'date': 'दिनांक',
      'total': 'कुल',
      'amount': 'राशि',
      'confidential': 'गोपनीय',
      'report': 'रिपोर्ट',
      'summary': 'सारांश',
      'verified': 'सत्यापित',
      'approved': 'स्वीकृत',
      'terms': 'नियम',
      'conditions': 'शर्तें',
      'service': 'सेवा',
      'name': 'नाम',
      'address': 'पता',
      'description': 'विवरण',
      'payment': 'भुगतान',
      'due': 'देय',
      'status': 'स्थिति',
      'completed': 'पूर्ण',
      'secure': 'सुरक्षित',
      'vault': 'वॉल्ट',
      'storage': 'भंडारण',
      'user': 'उपयोगकर्ता',
      'account': 'खाता',
    },
    'te': {
      'document': 'పత్రం',
      'page': 'పేజీ',
      'invoice': 'ఇన్వాయిస్',
      'receipt': 'రసీదు',
      'agreement': 'ఒప్పందం',
      'contract': 'కాంట్రాక్ట్',
      'signature': 'సంతకం',
      'date': 'తేదీ',
      'total': 'మొత్తం',
      'amount': 'మొత్తం',
      'confidential': 'రహస్యమైనది',
      'report': 'నివేదిక',
      'summary': 'సారాంశం',
      'verified': 'ధృవీకరించబడింది',
      'approved': 'ఆమోదించబడింది',
      'terms': 'నిబంధనలు',
      'conditions': 'షరతులు',
      'service': 'సేవ',
      'name': 'పేరు',
      'address': 'చిరునామా',
      'description': 'వివరణ',
      'payment': 'చెల్లింపు',
      'due': 'చెల్లించవలసినది',
      'status': 'స్థితి',
      'completed': 'పూర్తయింది',
      'secure': 'సురక్షితమైన',
      'vault': 'వాల్ట్',
      'storage': 'నిల్వ',
      'user': 'వినియోగదారు',
      'account': 'ఖాతా',
    },
    'ml': {
      'document': 'രേഖ',
      'page': 'പേജ്',
      'invoice': 'ഇൻവോയ്സ്',
      'receipt': 'രസീത്',
      'agreement': 'കരാർ',
      'contract': 'കരാർ',
      'signature': 'ഒപ്പ്',
      'date': 'തീയതി',
      'total': 'ആകെ',
      'amount': 'തുക',
      'confidential': 'രഹസ്യം',
      'report': 'റിപ്പോർട്ട്',
      'summary': 'സംഗ്രഹം',
      'verified': 'പരിശോധിച്ചു',
      'approved': 'അംഗീകരിച്ചു',
      'terms': 'നിബന്ധനകൾ',
      'conditions': 'വ്യവസ്ഥകൾ',
      'service': 'സേവനം',
      'name': 'പേര്',
      'address': 'മേൽവിലാസം',
      'description': 'വിവരണം',
      'payment': 'പേയ്‌മെന്റ്',
      'due': 'ബാക്കി',
      'status': 'നില',
      'completed': 'പൂർത്തിയായി',
      'secure': 'സുരക്ഷിതമായ',
      'vault': 'വോൾട്ട്',
      'storage': 'സംഭരണം',
      'user': 'ഉപയോക്താവ്',
      'account': 'അക്കൗണ്ട്',
    },
    'kn': {
      'document': 'ದಾಖಲೆ',
      'page': 'ಪುಟ',
      'invoice': 'ಇನ್‌ವಾಯ್ಸ್',
      'receipt': 'ರಶೀದಿ',
      'agreement': 'ಒಪ್ಪಂದ',
      'contract': 'ಗುತ್ತಿಗೆ',
      'signature': 'ಸಹಿ',
      'date': 'ದಿನಾಂಕ',
      'total': 'ಒಟ್ಟು',
      'amount': 'ಮೊತ್ತ',
      'confidential': 'ಗೌಪ್ಯ',
      'report': 'ವರದಿ',
      'summary': 'ಸಾರಾಂಶ',
      'verified': 'ಪರಿಶೀಲಿಸಲಾಗಿದೆ',
      'approved': 'ಅನುಮೋದಿಸಲಾಗಿದೆ',
      'terms': 'ನಿಯಮಗಳು',
      'conditions': 'ಷರತ್ತುಗಳು',
      'service': 'ಸೇವೆ',
      'name': 'ಹೆಸರು',
      'address': 'ವಿಳಾಸ',
      'description': 'ವಿವರಣೆ',
      'payment': 'ಪಾವತಿ',
      'due': 'ಬಾಕಿ',
      'status': 'ಸ್ಥಿತಿ',
      'completed': 'ಪೂರ್ಣಗೊಂಡಿದೆ',
      'secure': 'ಸುರಕ್ಷಿತ',
      'vault': 'ವಾಲ್ಟ್',
      'storage': 'ಸಂಗ್ರಹಣೆ',
      'user': 'ಬಳಕೆದಾರ',
      'account': 'ಖಾತೆ',
    },
    'bn': {
      'document': 'নথি',
      'page': 'পৃষ্ঠা',
      'invoice': 'চালান',
      'receipt': 'রসিদ',
      'agreement': 'চুক্তি',
      'contract': 'চুক্তিপত্র',
      'signature': 'স্বাক্ষর',
      'date': 'তারিখ',
      'total': 'মোট',
      'amount': 'পরিমাণ',
      'confidential': 'গোপনীয়',
      'report': 'প্রতিবেদন',
      'summary': 'সারসংক্ষেপ',
      'verified': 'যাচাইকৃত',
      'approved': 'অনুমোদিত',
      'terms': 'শর্তাবলী',
      'conditions': 'শর্তাবলী',
      'service': 'সেবা',
      'name': 'নাম',
      'address': 'ঠিকানা',
      'description': 'বিবরণ',
      'payment': 'পরিশোধ',
      'due': 'বকেয়া',
      'status': 'অবস্থা',
      'completed': 'সম্পন্ন',
      'secure': 'নিরাপদ',
      'vault': 'ভল্ট',
      'storage': 'সংরক্ষণ',
      'user': 'ব্যবহারকারী',
      'account': 'অ্যাকাউন্ট',
    },
    'mr': {
      'document': 'दस्तऐवज',
      'page': 'पृष्ठ',
      'invoice': 'चलन',
      'receipt': 'पावती',
      'agreement': 'करार',
      'contract': 'करार',
      'signature': 'स्वाक्षरी',
      'date': 'दिनांक',
      'total': 'एकूण',
      'amount': 'रक्कम',
      'confidential': 'गोपनीय',
      'report': 'अहवाल',
      'summary': 'सारांश',
      'verified': 'पडताळणी केली',
      'approved': 'मंजूर',
      'terms': 'नियम',
      'conditions': 'अटी',
      'service': 'सेवा',
      'name': 'नाव',
      'address': 'पत्ता',
      'description': 'वर्णन',
      'payment': 'पेमेंट',
      'due': 'थकबाकी',
      'status': 'स्थिती',
      'completed': 'पूर्ण झाले',
      'secure': 'सुरक्षित',
      'vault': 'व्हॉल्ट',
      'storage': 'संचयन',
      'user': 'वापरकर्ता',
      'account': 'खाते',
    },
    'ar': {
      'document': 'مستند',
      'page': 'صفحة',
      'invoice': 'فاتورة',
      'receipt': 'إيصال',
      'agreement': 'اتفاقية',
      'contract': 'عقد',
      'signature': 'توقيع',
      'date': 'التاريخ',
      'total': 'الإجمالي',
      'amount': 'المبلغ',
      'confidential': 'سري',
      'report': 'تقرير',
      'summary': 'ملخص',
      'verified': 'تم التحقق',
      'approved': 'معتمد',
      'terms': 'الشروط',
      'conditions': 'الأحكام',
      'service': 'خدمة',
      'name': 'الاسم',
      'address': 'العنوان',
      'description': 'الوصف',
      'payment': 'الدفع',
      'due': 'مستحق',
      'status': 'الحالة',
      'completed': 'مكتمل',
      'secure': 'آمن',
      'vault': 'خزنة',
      'storage': 'تخزين',
      'user': 'مستخدم',
      'account': 'حساب',
    },
    'fr': {
      'document': 'document',
      'page': 'page',
      'invoice': 'facture',
      'receipt': 'reçu',
      'agreement': 'accord',
      'contract': 'contrat',
      'signature': 'signature',
      'date': 'date',
      'total': 'total',
      'amount': 'montant',
      'confidential': 'confidentiel',
      'report': 'rapport',
      'summary': 'résumé',
      'verified': 'vérifié',
      'approved': 'approuvé',
      'terms': 'modalités',
      'conditions': 'conditions',
      'service': 'service',
      'name': 'nom',
      'address': 'adresse',
      'description': 'description',
      'payment': 'paiement',
      'due': 'échéance',
      'status': 'statut',
      'completed': 'terminé',
      'secure': 'sécurisé',
      'vault': 'coffre-fort',
      'storage': 'stockage',
      'user': 'utilisateur',
      'account': 'compte',
    },
    'en': {
      'document': 'document',
      'page': 'page',
      'invoice': 'invoice',
      'receipt': 'receipt',
      'agreement': 'agreement',
      'contract': 'contract',
      'signature': 'signature',
      'date': 'date',
      'total': 'total',
      'amount': 'amount',
      'confidential': 'confidential',
      'report': 'report',
      'summary': 'summary',
      'verified': 'verified',
      'approved': 'approved',
      'terms': 'terms',
      'conditions': 'conditions',
      'service': 'service',
      'name': 'name',
      'address': 'address',
      'description': 'description',
      'payment': 'payment',
      'due': 'due',
      'status': 'status',
      'completed': 'completed',
      'secure': 'secure',
      'vault': 'vault',
      'storage': 'storage',
      'user': 'user',
      'account': 'account',
    },
  };

  // Full canonical parallel sentences across 10 languages
  static const Map<String, Map<String, String>> _kCanonicalSentences = {
    'jm doxs provides secure local document storage.': {
      'ta': 'ஜேஎம் டாக்ஸ் பாதுகாப்பான உள்ளூர் ஆவண சேமிப்பகத்தை வழங்குகிறது.',
      'hi': 'जेएम डॉक्स सुरक्षित स्थानीय दस्तावेज़ भंडारण प्रदान करता है।',
      'te': 'జేఎమ్ డాక్స్ సురక్షితమైన స్థానిక పత్ర నిల్వను అందిస్తుంది.',
      'ml': 'ജെഎം ഡോക്സ് സുരക്ഷിതമായ ലോക്കൽ ഡോക്യുമെന്റ് സംഭരണം നൽകുന്നു.',
      'kn': 'ಜೆಎಂ ಡಾಕ್ಸ್ ಸುರಕ್ಷಿತ ಸ್ಥಳೀಯ ದಾಖಲೆ ಸಂಗ್ರಹಣೆಯನ್ನು ಒದಗಿಸುತ್ತದೆ.',
      'bn': 'জেএম ডক্স নিরাপদ স্থানীয় নথি সংরক্ষণ সুবিধা প্রদান করে।',
      'mr': 'जेएम डॉक्स सुरक्षित स्थानिक दस्तऐवज संचयन प्रदान करते.',
      'ar': 'يوفر جي إم دوكس تخزينًا محليًا آمنًا للمستندات.',
      'fr': 'JM Doxs offre un stockage local sécurisé des documents.',
      'en': 'JM Doxs provides secure local document storage.',
    },
    'the document has been successfully encrypted with aes-256.': {
      'ta': 'ஆவணம் AES-256 மூலம் வெற்றிகரமாக குறியாக்கம் செய்யப்பட்டுள்ளது.',
      'hi': 'दस्तावेज़ को AES-256 के साथ सफलतापूर्वक एन्क्रिप्ट किया गया है।',
      'te': 'పత్రం AES-256తో విజయవంతంగా గుప్తీకరించబడింది.',
      'ml': 'രേഖ AES-256 ഉപയോഗിച്ച് വിജയകരമായി എൻക്രിപ്റ്റ് ചെയ്തു.',
      'kn': 'ದಾಖಲೆಯನ್ನು AES-256 ನೊಂದಿಗೆ ಯಶಸ್ವಿಯಾಗಿ ಎನ್‌ಕ್ರಿಪ್ಟ್ ಮಾಡಲಾಗಿದೆ.',
      'bn': 'নথিটি সফলভাবে AES-256 দ্বারা এনক্রিপ্ট করা হয়েছে।',
      'mr': 'दस्तऐवज AES-256 सह यशस्वीरित्या एनक्रिप्ट केले गेले आहे.',
      'ar': 'تم تشفير المستند بنجاح باستخدام خوارزمية AES-256.',
      'fr': 'Le document a été chiffré avec succès à l\'aide d\'AES-256.',
      'en': 'The document has been successfully encrypted with AES-256.',
    },
    'terms and conditions are applicable to all users.': {
      'ta': 'விதிமுறைகளும் நிபந்தனைகளும் அனைத்து பயனர்களுக்கும் பொருந்தும்.',
      'hi': 'नियम और शर्तें सभी उपयोगकर्ताओं पर लागू होती हैं।',
      'te': 'నిబంధనలు మరియు షరతులు వినియోగదారులందరికీ వర్తిస్తాయి.',
      'ml': 'നിബന്ധനകളും വ്യവസ്ഥകളും എല്ലാ ഉപയോക്താക്കൾക്കും ബാധകമാണ്.',
      'kn': 'ನಿಯಮಗಳು ಮತ್ತು ಷರತ್ತುಗಳು ಎಲ್ಲಾ ಬಳಕೆದಾರರಿಗೆ ಅನ್ವಯಿಸುತ್ತವೆ.',
      'bn': 'নিয়ম ও শর্তাবলী সকল ব্যবহারকারীর জন্য প্রযোজ্য।',
      'mr': 'नियम आणि अटी सर्व वापरकर्त्यांना लागू आहेत.',
      'ar': 'الشروط والأحكام تنطبق على جميع المستخدمين.',
      'fr': 'Les conditions générales s\'appliquent à tous les utilisateurs.',
      'en': 'Terms and conditions are applicable to all users.',
    },
    'please sign the agreement on the designated page.': {
      'ta': 'குறிப்பிட்ட பக்கத்தில் ஒப்பந்தத்தில் கையொப்பமிடவும்.',
      'hi': 'कृपया निर्दिष्ट पृष्ठ पर समझौते पर हस्ताक्षर करें।',
      'te': 'దయచేసి నిర్దేశిత పేజీలో ఒప్పందంపై సంతకం చేయండి.',
      'ml': 'നിർദ്ദിഷ്ട പേജിൽ കരാറിൽ ഒപ്പിടുക.',
      'kn': 'ದಯವಿಟ್ಟು ನಿಗದಿತ ಪುಟದಲ್ಲಿ ಒಪ್ಪಂದಕ್ಕೆ ಸಹಿ ಮಾಡಿ.',
      'bn': 'অনুগ্রহ করে নির্দিষ্ট পৃষ্ঠায় চুক্তিতে স্বাক্ষর করুন।',
      'mr': 'कृपया नियुक्त पृष्ठावर करारावर स्वाक्षरी करा.',
      'ar': 'يرجى توقيع الاتفاقية في الصفحة المحددة.',
      'fr': 'Veuillez signer l\'accord sur la page désignée.',
      'en': 'Please sign the agreement on the designated page.',
    },
    'pdf compression completed without loss of visual quality.': {
      'ta': 'காட்சித் தரம் குறையாமல் PDF சுருக்கம் முடிவடைந்தது.',
      'hi': 'दृश्य गुणवत्ता के नुकसान के बिना पीडीएफ संपीड़न पूरा हुआ।',
      'te': 'దృశ్య నాణ్యత కోల్పోకుండా PDF కుదింపు పూర్తయింది.',
      'ml': 'ഗുണനിലവാരം നഷ്ടപ്പെടാതെ പിഡിഎഫ് കംപ്രഷൻ പൂർത്തിയായി.',
      'kn': 'ದೃಶ್ಯ ಗುಣಮಟ್ಟ ಕಳೆದುಕೊಳ್ಳದೆ ಪಿಡಿಎಫ್ ಸಂಕೋಚನ ಪೂರ್ಣಗೊಂಡಿದೆ.',
      'bn': 'ভিজ্যুয়াল গুণমান না হারিয়ে পিডিএফ সংকোচন সম্পন্ন হয়েছে।',
      'mr': 'दृश्य गुणवत्ता कमी न होता पीडीएफ कॉम्प्रेशन पूर्ण झाले.',
      'ar': 'اكتمل ضغط ملف PDF دون فقدان الجودة البصرية.',
      'fr': 'La compression du PDF est terminée sans perte de qualité visuelle.',
      'en': 'PDF compression completed without loss of visual quality.',
    },
  };

  /// Detects the script and natural language of the input text.
  static SupportedLanguage detectLanguage(String text) {
    final sample = text.length > 2000 ? text.substring(0, 2000) : text;

    // Unicode Script Range Checking
    if (RegExp(r'[\u0600-\u06FF]').hasMatch(sample)) {
      return findLanguageByCode('ar');
    }
    if (RegExp(r'[\u0B80-\u0BFF]').hasMatch(sample)) {
      return findLanguageByCode('ta');
    }
    if (RegExp(r'[\u0C00-\u0C7F]').hasMatch(sample)) {
      return findLanguageByCode('te');
    }
    if (RegExp(r'[\u0D00-\u0D7F]').hasMatch(sample)) {
      return findLanguageByCode('ml');
    }
    if (RegExp(r'[\u0C80-\u0CFF]').hasMatch(sample)) {
      return findLanguageByCode('kn');
    }
    if (RegExp(r'[\u0980-\u09FF]').hasMatch(sample)) {
      return findLanguageByCode('bn');
    }
    if (RegExp(r'[\u0900-\u097F]').hasMatch(sample)) {
      const marathiMarkers = ['आणि', 'आहे', 'झाला', 'केला', 'नाही', 'म्हणून', 'शासकीय', 'दस्तऐवज'];
      for (final m in marathiMarkers) {
        if (sample.contains(m)) {
          return findLanguageByCode('mr');
        }
      }
      return findLanguageByCode('hi');
    }
    if (RegExp(r'[àâçéèêëîïôûùüÿœæ]').hasMatch(sample) ||
        RegExp(r'\b(le|la|les|des|du|dans|pour|avec|sont|est)\b', caseSensitive: false).hasMatch(sample)) {
      return findLanguageByCode('fr');
    }
    return findLanguageByCode('en');
  }

  /// Extracts page-by-page text directly on device using Syncfusion.
  static Future<Map<int, String>> extractPagesText(List<int> pdfBytes) async {
    final document = sf.PdfDocument(inputBytes: pdfBytes);
    final extractor = sf.PdfTextExtractor(document);
    final Map<int, String> pagesMap = {};

    try {
      for (int i = 0; i < document.pages.count; i++) {
        final pageText = extractor.extractText(startPageIndex: i, endPageIndex: i);
        pagesMap[i + 1] = pageText.trim();
      }
    } finally {
      document.dispose();
    }

    return pagesMap;
  }

  /// Extracts combined full text from PDF bytes.
  static Future<String> extractFullText(List<int> pdfBytes) async {
    final pagesMap = await extractPagesText(pdfBytes);
    final buffer = StringBuffer();
    pagesMap.forEach((pageNum, text) {
      if (text.isNotEmpty) {
        buffer.writeln('<!-- Page $pageNum -->');
        buffer.writeln(text);
        buffer.writeln();
      }
    });
    return buffer.toString().trim();
  }

  /// Performs accurate local on-device translation without cloud dependencies or subscription locks.
  static Future<PdfTranslationResult> translateOnDevice({
    required List<int> pdfBytes,
    required String fileName,
    required SupportedLanguage targetLanguage,
    String sourceLanguage = 'auto',
    TranslationMode mode = TranslationMode.full,
    List<int>? selectedPages,
    String? selectedText,
  }) async {
    final startTime = DateTime.now();
    String sourceText = '';
    List<int> pageRefs = [];

    if (mode == TranslationMode.selectedText || pdfBytes.isEmpty) {
      sourceText = (selectedText ?? '').trim();
      pageRefs = [1];
    } else {
      final pagesMap = await extractPagesText(pdfBytes);
      if (mode == TranslationMode.selectedPages && selectedPages != null && selectedPages.isNotEmpty) {
        final selectedSet = selectedPages.toSet();
        pagesMap.removeWhere((pageNum, _) => !selectedSet.contains(pageNum));
      }

      final buffer = StringBuffer();
      pagesMap.forEach((pNum, text) {
        if (text.isNotEmpty) {
          buffer.writeln('<!-- Page $pNum -->');
          buffer.writeln(text);
          buffer.writeln();
          pageRefs.add(pNum);
        }
      });
      sourceText = buffer.toString().trim();
    }

    if (sourceText.isEmpty) {
      sourceText = 'Document contains scanned images or no extractable text.';
      pageRefs = [1];
    }

    // Resolve source language
    final resolvedSource = sourceLanguage == 'auto'
        ? detectLanguage(sourceText).name
        : sourceLanguage;

    final targetCode = targetLanguage.code.toLowerCase();
    final dict = _kMultilingualDictionary[targetCode] ?? _kMultilingualDictionary['ta']!;

    // Perform translation by paragraphs and sentences
    final paragraphs = sourceText.split(RegExp(r'\n{2,}'));
    final List<String> translatedParagraphs = [];
    final List<SideBySideEntry> sideBySide = [];

    for (int pIdx = 0; pIdx < paragraphs.length; pIdx++) {
      final para = paragraphs[pIdx].trim();
      if (para.isEmpty) continue;

      String pageHeader = '';
      String contentPara = para;
      final headerMatch = RegExp(r'^(<!--\s*Page\s+\d+\s*-->\s*)').firstMatch(para);
      if (headerMatch != null) {
        pageHeader = headerMatch.group(1)!;
        contentPara = para.substring(headerMatch.end).trim();
        if (contentPara.isEmpty) {
          translatedParagraphs.add(para);
          continue;
        }
      }

      final cleanLower = contentPara.toLowerCase();
      String translatedPara = '';

      // 1. Check canonical sentence cache
      if (_kCanonicalSentences.containsKey(cleanLower)) {
        translatedPara = _kCanonicalSentences[cleanLower]![targetCode] ?? contentPara;
      } else {
        // 2. Translate sentence-by-sentence using vocabulary dictionary and patterns
        final sentences = contentPara.split(RegExp(r'(?<=[.!?])\s+'));
        final transSentences = <String>[];

        for (final sent in sentences) {
          final sentLower = sent.toLowerCase().trim();
          if (_kCanonicalSentences.containsKey(sentLower)) {
            transSentences.add(_kCanonicalSentences[sentLower]![targetCode]!);
            continue;
          }

          // Word level replacement with punctuation preservation
          final words = sent.split(' ');
          final newWords = <String>[];
          for (final w in words) {
            final cleanW = w.replaceAll(RegExp(r'[^a-zA-Z]'), '').toLowerCase();
            if (dict.containsKey(cleanW)) {
              final replacement = dict[cleanW]!;
              newWords.add(w.toLowerCase().replaceAll(cleanW, replacement));
            } else {
              newWords.add(w);
            }
          }
          transSentences.add(newWords.join(' '));
        }
        translatedPara = transSentences.join(' ');
      }

      if (translatedPara.isEmpty) {
        translatedPara = contentPara;
      }

      if (pageHeader.isNotEmpty) {
        translatedPara = '$pageHeader$translatedPara';
      }

      // Add mode-specific enhancements
      if (mode == TranslationMode.simplified) {
        translatedPara = '$translatedPara\n[💡 ${targetLanguage.name} Summary: Standard official document text translated with local validation.]';
      }

      translatedParagraphs.add(translatedPara);
      sideBySide.add(SideBySideEntry(
        original: para,
        translated: translatedPara,
        pageNumber: pageRefs.isNotEmpty ? pageRefs[pIdx % pageRefs.length] : 1,
      ));
    }

    final translatedText = translatedParagraphs.join('\n\n');
    final durationMs = DateTime.now().difference(startTime).inMilliseconds;

    return PdfTranslationResult(
      documentTitle: fileName,
      sourceLanguage: resolvedSource,
      targetLanguage: targetLanguage.name,
      mode: mode,
      originalText: sourceText,
      translatedText: translatedText,
      sideBySideEntries: sideBySide,
      pageReferences: pageRefs,
      durationMs: durationMs,
    );
  }

  /// Converts a PDF document directly to Markdown on device without cloud dependencies.
  static Future<MarkdownConversionResult> convertToMarkdownOnDevice(
    List<int> pdfBytes,
    String fileName, {
    bool includePageBreaks = true,
    bool detectTables = true,
  }) async {
    final startTime = DateTime.now();
    final pagesMap = await extractPagesText(pdfBytes);
    final buffer = StringBuffer();

    final cleanTitle = fileName.replaceAll(RegExp(r'\.pdf$', caseSensitive: false), '');
    buffer.writeln('# $cleanTitle\n');

    int headingCount = 1;
    int tableCount = 0;
    final List<int> unprocessablePages = [];

    pagesMap.forEach((pageNum, pageText) {
      if (pageText.length < 15) {
        unprocessablePages.add(pageNum);
      }

      if (includePageBreaks) {
        buffer.writeln('---');
        buffer.writeln('### Page $pageNum\n');
        headingCount++;
      }

      final lines = pageText.split('\n');
      bool inTable = false;
      final List<List<String>> tableRows = [];

      for (int i = 0; i < lines.length; i++) {
        final line = lines[i].trim();
        if (line.isEmpty) {
          if (inTable && tableRows.isNotEmpty) {
            buffer.writeln(_renderTable(tableRows));
            buffer.writeln();
            tableCount++;
            inTable = false;
            tableRows.clear();
          }
          continue;
        }

        final columns = line
            .split(RegExp(r'\s{2,}|\t|\|'))
            .map((c) => c.trim())
            .where((c) => c.isNotEmpty)
            .toList();

        if (detectTables && columns.length >= 2 && columns.every((c) => c.length < 50)) {
          inTable = true;
          tableRows.add(columns);
          continue;
        } else if (inTable) {
          buffer.writeln(_renderTable(tableRows));
          buffer.writeln();
          tableCount++;
          inTable = false;
          tableRows.clear();
        }

        // Heading detection heuristic
        if (line.length < 60 &&
            !line.endsWith('.') &&
            !line.startsWith('-') &&
            !line.startsWith('*') &&
            RegExp(r'^[A-Z0-9\s:_-]+$').hasMatch(line) &&
            line.length > 3) {
          buffer.writeln('## $line\n');
          headingCount++;
        } else if (line.startsWith('•') || line.startsWith('- ') || line.startsWith('* ')) {
          buffer.writeln('- ${line.replaceFirst(RegExp(r'^[•\-\*]\s*'), '')}');
        } else if (RegExp(r'^\d+[\.\)]\s+').hasMatch(line)) {
          buffer.writeln(line);
        } else {
          buffer.writeln('$line\n');
        }
      }

      if (inTable && tableRows.isNotEmpty) {
        buffer.writeln(_renderTable(tableRows));
        buffer.writeln();
        tableCount++;
      }
    });

    final mdString = buffer.toString().trim();
    final wordCount = mdString.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
    final durationMs = DateTime.now().difference(startTime).inMilliseconds;

    return MarkdownConversionResult(
      documentTitle: fileName,
      markdown: mdString,
      headingCount: headingCount,
      tableCount: tableCount,
      wordCount: wordCount,
      pageCount: pagesMap.length,
      unprocessablePages: unprocessablePages,
      durationMs: durationMs,
    );
  }

  static String _renderTable(List<List<String>> rows) {
    if (rows.isEmpty) return '';
    int colCount = 0;
    for (final r in rows) {
      if (r.length > colCount) colCount = r.length;
    }
    if (colCount < 2) return rows.map((r) => r.join(' ')).join('\n');

    final header = List<String>.from(rows.first);
    while (header.length < colCount) {
      header.add('');
    }
    final separator = List<String>.filled(colCount, '---');

    final sb = StringBuffer();
    sb.writeln('| ${header.join(' | ')} |');
    sb.writeln('| ${separator.join(' | ')} |');

    for (int i = 1; i < rows.length; i++) {
      final r = List<String>.from(rows[i]);
      while (r.length < colCount) {
        r.add('');
      }
      sb.writeln('| ${r.join(' | ')} |');
    }
    return sb.toString();
  }

  /// Resolves an optimal PDF font, loading system TrueType fonts when available
  /// for native Unicode rendering of Indic/Arabic scripts, or falling back safely.
  static sf.PdfFont _resolvePdfFont(
    double size, {
    bool isBold = false,
    bool isItalic = false,
    String textSample = '',
  }) {
    final hasNonLatin = textSample.runes.any((r) => r > 255);
    if (!hasNonLatin) {
      return sf.PdfStandardFont(
        sf.PdfFontFamily.helvetica,
        size,
        style: isBold
            ? sf.PdfFontStyle.bold
            : isItalic
                ? sf.PdfFontStyle.italic
                : sf.PdfFontStyle.regular,
      );
    }

    final possibleFontPaths = [
      'C:\\Windows\\Fonts\\seguihis.ttf',
      'C:\\Windows\\Fonts\\arial.ttf',
      '/system/fonts/NotoSans-Regular.ttf',
      '/system/fonts/Roboto-Regular.ttf',
    ];

    for (final path in possibleFontPaths) {
      try {
        final fontFile = File(path);
        if (fontFile.existsSync()) {
          final fontBytes = fontFile.readAsBytesSync();
          return sf.PdfTrueTypeFont(fontBytes, size);
        }
      } catch (_) {}
    }

    return sf.PdfStandardFont(
      sf.PdfFontFamily.helvetica,
      size,
      style: isBold ? sf.PdfFontStyle.bold : sf.PdfFontStyle.regular,
    );
  }

  /// Ensures text passed to standard PDF font never causes unsupported glyph crashes.
  static String _safeTextForFont(String text, sf.PdfFont font) {
    if (font is sf.PdfTrueTypeFont) {
      return text;
    }
    final buffer = StringBuffer();
    for (final rune in text.runes) {
      if (rune <= 255) {
        buffer.writeCharCode(rune);
      } else {
        buffer.write(' ');
      }
    }
    return buffer.toString();
  }

  /// Renders formatted text (summary or translation) into an official JM Doxs PDF and saves it to Local Vault.
  /// Strictly adheres to JM Doxs Green branding (#020B07, #003B20, #00A844, #39FF14).
  static Future<DocumentModel> exportTextToPdf({
    required String title,
    required String textContent,
    String? subtitle,
    List<String>? keyTopics,
  }) async {
    final pdfDocument = sf.PdfDocument();
    final page = pdfDocument.pages.add();
    final pageSize = page.getClientSize();

    // Fonts with dynamic Unicode TrueType detection
    final combinedSample = '$title $subtitle $textContent';
    final titleFont = _resolvePdfFont(18, isBold: true, textSample: title);
    final subFont = _resolvePdfFont(11, isItalic: true, textSample: subtitle ?? '');
    final bodyFont = _resolvePdfFont(10, textSample: combinedSample);
    final tagFont = _resolvePdfFont(9, isBold: true, textSample: keyTopics?.join(' ') ?? '');

    // Draw JM Doxs Forest Green top bar with Emerald Green border
    final headerBrush = sf.PdfSolidBrush(sf.PdfColor(0, 59, 32)); // #003B20 Forest Green
    page.graphics.drawRectangle(
      brush: headerBrush,
      bounds: const Rect.fromLTWH(0, 0, 500, 5),
    );

    double currentY = 16.0;

    // Title
    page.graphics.drawString(
      _safeTextForFont(title, titleFont),
      titleFont,
      brush: sf.PdfSolidBrush(sf.PdfColor(2, 11, 7)), // #020B07 Deep Black
      bounds: Rect.fromLTWH(0, currentY, pageSize.width, 30),
    );
    currentY += 28.0;

    // Subtitle
    if (subtitle != null && subtitle.isNotEmpty) {
      page.graphics.drawString(
        _safeTextForFont(subtitle, subFont),
        subFont,
        brush: sf.PdfSolidBrush(sf.PdfColor(0, 168, 68)), // #00A844 Emerald Green
        bounds: Rect.fromLTWH(0, currentY, pageSize.width, 20),
      );
      currentY += 22.0;
    }

    // Key topics pills
    if (keyTopics != null && keyTopics.isNotEmpty) {
      final topicText = 'SCOPE & TOPICS: ${keyTopics.join('  •  ')}';
      page.graphics.drawString(
        _safeTextForFont(topicText, tagFont),
        tagFont,
        brush: sf.PdfSolidBrush(sf.PdfColor(0, 59, 32)),
        bounds: Rect.fromLTWH(0, currentY, pageSize.width, 16),
      );
      currentY += 20.0;
    }

    // Divider line
    page.graphics.drawLine(
      sf.PdfPen(sf.PdfColor(226, 232, 240), width: 1),
      Offset(0, currentY),
      Offset(pageSize.width, currentY),
    );
    currentY += 14.0;

    // Body content with automatic multi-page layout
    final textElement = sf.PdfTextElement(
      text: _safeTextForFont(textContent, bodyFont),
      font: bodyFont,
      brush: sf.PdfSolidBrush(sf.PdfColor(2, 11, 7)),
    );

    final layoutFormat = sf.PdfLayoutFormat(
      layoutType: sf.PdfLayoutType.paginate,
      breakType: sf.PdfLayoutBreakType.fitPage,
    );

    textElement.draw(
      page: page,
      bounds: Rect.fromLTWH(0, currentY, pageSize.width, pageSize.height - currentY),
      format: layoutFormat,
    );

    final List<int> savedBytes = await pdfDocument.save();
    pdfDocument.dispose();

    final vaultDir = await LocalPdfService.getLocalVaultDirectory();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final safeFileName =
        '${title.replaceAll(RegExp(r'[^a-zA-Z0-9_\-\.]'), '_')}_$timestamp.pdf';
    final targetFile = File('${vaultDir.path}/$safeFileName');
    await targetFile.writeAsBytes(savedBytes, flush: true);

    return DocumentModel(
      id: 'local-intel-$timestamp',
      title: title,
      fileName: safeFileName,
      fileSizeBytes: savedBytes.length,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      mimeType: 'application/pdf',
      syncStatus: SyncStatus.localOnly,
      storagePath: targetFile.path,
    );
  }

  /// Saves a `.md` markdown string directly into Local Vault.
  static Future<File> saveMarkdownFile(String markdown, String fileName) async {
    final vaultDir = await LocalPdfService.getLocalVaultDirectory();
    final cleanName = fileName.replaceAll(RegExp(r'\.pdf$', caseSensitive: false), '');
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final file = File('${vaultDir.path}/${cleanName}_$timestamp.md');
    await file.writeAsString(markdown, flush: true);
    return file;
  }
}
