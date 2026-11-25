import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

/// Centralized Localizations System for Vertex Docs Mobile.
///
/// Supports English (`en`), Tamil (`ta`), and Hindi (`hi`).
class AppLocalizations {
  final Locale locale;

  AppLocalizations(this.locale);

  static AppLocalizations of(BuildContext context) {
    final instance = Localizations.of<AppLocalizations>(
      context,
      AppLocalizations,
    );
    return instance ?? AppLocalizations(const Locale('en'));
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  static const List<Locale> supportedLocales = [
    Locale('en'),
    Locale('ta'),
    Locale('hi'),
  ];

  static List<LocalizationsDelegate<dynamic>> get localizationsDelegates =>
      const [
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ];

  // Helper getters
  bool get isTamil => locale.languageCode == 'ta';
  bool get isHindi => locale.languageCode == 'hi';
  bool get isEnglish => locale.languageCode == 'en';

  // --- GENERAL APP & BRANDING ---
  String get appName => 'VERTEX DOCS';
  String get appSubtitle {
    switch (locale.languageCode) {
      case 'ta':
        return 'உங்கள் ஆவணங்கள். ஒரு பாதுகாப்பான இடம்.';
      case 'hi':
        return 'आपके दस्तावेज़। एक सुरक्षित स्थान।';
      default:
        return 'Your Documents. One Secure Place.';
    }
  }

  // --- COMMON ACTIONS & BUTTONS ---
  String get save {
    switch (locale.languageCode) {
      case 'ta':
        return 'சேமி';
      case 'hi':
        return 'सहेजें';
      default:
        return 'Save';
    }
  }

  String get cancel {
    switch (locale.languageCode) {
      case 'ta':
        return 'ரத்துசெய்';
      case 'hi':
        return 'रद्द करें';
      default:
        return 'Cancel';
    }
  }

  String get close {
    switch (locale.languageCode) {
      case 'ta':
        return 'மூடு';
      case 'hi':
        return 'बंद करें';
      default:
        return 'Close';
    }
  }

  String get edit {
    switch (locale.languageCode) {
      case 'ta':
        return 'திருத்து';
      case 'hi':
        return 'संपादित करें';
      default:
        return 'Edit';
    }
  }

  String get delete {
    switch (locale.languageCode) {
      case 'ta':
        return 'நீக்கு';
      case 'hi':
        return 'हटाएं';
      default:
        return 'Delete';
    }
  }

  String get retry {
    switch (locale.languageCode) {
      case 'ta':
        return 'மீண்டும் முயற்சி செய்';
      case 'hi':
        return 'पुनः प्रयास करें';
      default:
        return 'Retry';
    }
  }

  String get search {
    switch (locale.languageCode) {
      case 'ta':
        return 'தேடு';
      case 'hi':
        return 'खोजें';
      default:
        return 'Search';
    }
  }

  String get continueText {
    switch (locale.languageCode) {
      case 'ta':
        return 'தொடரவும்';
      case 'hi':
        return 'जारी रखें';
      default:
        return 'Continue';
    }
  }

  String get apply {
    switch (locale.languageCode) {
      case 'ta':
        return 'பயன்படுத்து';
      case 'hi':
        return 'लागू करें';
      default:
        return 'Apply';
    }
  }

  String get back {
    switch (locale.languageCode) {
      case 'ta':
        return 'பின்செல்';
      case 'hi':
        return 'पीछे जाएं';
      default:
        return 'Back';
    }
  }

  // --- NAVIGATION TABS ---
  String get tabHome {
    switch (locale.languageCode) {
      case 'ta':
        return 'முகப்பு';
      case 'hi':
        return 'होम';
      default:
        return 'Home';
    }
  }

  String get tabAiAgent {
    switch (locale.languageCode) {
      case 'ta':
        return 'AI முகவர்';
      case 'hi':
        return 'AI एजेंट';
      default:
        return 'AI Agent';
    }
  }

  String get tabDocuments {
    switch (locale.languageCode) {
      case 'ta':
        return 'ஆவணங்கள்';
      case 'hi':
        return 'दस्तावेज़';
      default:
        return 'Documents';
    }
  }

  String get tabCreate {
    switch (locale.languageCode) {
      case 'ta':
        return 'உருவாக்கு';
      case 'hi':
        return 'बनाएं';
      default:
        return 'Create';
    }
  }

  String get tabPdfTools {
    switch (locale.languageCode) {
      case 'ta':
        return 'PDF கருவிகள்';
      case 'hi':
        return 'PDF उपकरण';
      default:
        return 'PDF Tools';
    }
  }

  String get tabProfile {
    switch (locale.languageCode) {
      case 'ta':
        return 'சுயவிவரம்';
      case 'hi':
        return 'प्रोफ़ाइल';
      default:
        return 'Profile';
    }
  }

  // --- APPLICATION PREFERENCES & SETTINGS ---
  String get applicationPreferences {
    switch (locale.languageCode) {
      case 'ta':
        return 'பயன்பாட்டு விருப்பத்தேர்வுகள்';
      case 'hi':
        return 'एप्लिकेशन प्राथमिकताएं';
      default:
        return 'Application Preferences';
    }
  }

  String get themeMode {
    switch (locale.languageCode) {
      case 'ta':
        return 'தீம் பயன்முறை';
      case 'hi':
        return 'थीम मोड';
      default:
        return 'Theme Mode';
    }
  }

  String get appLanguage {
    switch (locale.languageCode) {
      case 'ta':
        return 'பயன்பாட்டு மொழி';
      case 'hi':
        return 'ऐप की भाषा';
      default:
        return 'App Language';
    }
  }

  String get pushNotifications {
    switch (locale.languageCode) {
      case 'ta':
        return 'புஷ் அறிவிப்புகள்';
      case 'hi':
        return 'पुश सूचनाएं';
      default:
        return 'Push Notifications';
    }
  }

  String get pushNotificationsDesc {
    switch (locale.languageCode) {
      case 'ta':
        return 'பணிப்பாய்வு முடிவுகள் மற்றும் ஆவண எச்சரிக்கைகள்';
      case 'hi':
        return 'वर्कफ़्लो पूर्णता और दस्तावेज़ अलर्ट';
      default:
        return 'Workflow completions and document alerts';
    }
  }

  String get emailUpdates {
    switch (locale.languageCode) {
      case 'ta':
        return 'மின்னஞ்சல் புதுப்பிப்புகள்';
      case 'hi':
        return 'ईमेल अपडेट';
      default:
        return 'Email Updates';
    }
  }

  String get emailUpdatesDesc {
    switch (locale.languageCode) {
      case 'ta':
        return 'பாதுகாப்பு சுருக்கம் & மாதாந்திர அறிக்கைகள்';
      case 'hi':
        return 'सुरक्षा सारांश और मासिक रिपोर्ट';
      default:
        return 'Security digest & monthly usage reports';
    }
  }

  String get autoSyncVault {
    switch (locale.languageCode) {
      case 'ta':
        return 'தானியங்கி ஒத்திசைவு வால்ட்';
      case 'hi':
        return 'ऑटो-सिंक स्थानीय वॉल्ट';
      default:
        return 'Auto-Sync Local Vault';
    }
  }

  String get autoSyncVaultDesc {
    switch (locale.languageCode) {
      case 'ta':
        return 'வைஃபை இணைப்பில் இருக்கும்போது தானாக மேகக்கணியுடன் ஒத்திசைக்கவும்';
      case 'hi':
        return 'वाई-फाई से कनेक्ट होने पर क्लाउड के साथ स्वचालित रूप से सिंक करें';
      default:
        return 'Sync encrypted files to cloud automatically when on Wi-Fi';
    }
  }

  // --- THEME OPTIONS ---
  String get themeSystem {
    switch (locale.languageCode) {
      case 'ta':
        return 'கணினி இயல்புநிலை';
      case 'hi':
        return 'सिस्टम डिफ़ॉल्ट';
      default:
        return 'System';
    }
  }

  String get themeLight {
    switch (locale.languageCode) {
      case 'ta':
        return 'வெளிச்சம் (Light)';
      case 'hi':
        return 'लाइट मोड';
      default:
        return 'Light';
    }
  }

  String get themeDark {
    switch (locale.languageCode) {
      case 'ta':
        return 'இருண்டது (Dark)';
      case 'hi':
        return 'डार्क मोड';
      default:
        return 'Dark';
    }
  }

  // --- PROFILE & ACCOUNT SETTINGS ---
  String get editProfile {
    switch (locale.languageCode) {
      case 'ta':
        return 'சுயவிவரத்தைத் திருத்து';
      case 'hi':
        return 'प्रोफ़ाइल संपादित करें';
      default:
        return 'Edit Profile';
    }
  }

  String get personalInfo {
    switch (locale.languageCode) {
      case 'ta':
        return 'தனிப்பட்ட தகவல்';
      case 'hi':
        return 'व्यक्तिगत जानकारी';
      default:
        return 'Personal Info';
    }
  }

  String get fullName {
    switch (locale.languageCode) {
      case 'ta':
        return 'முழுப் பெயர்';
      case 'hi':
        return 'पूरा नाम';
      default:
        return 'Full Name';
    }
  }

  String get emailAddress {
    switch (locale.languageCode) {
      case 'ta':
        return 'மின்னஞ்சல் முகவரி';
      case 'hi':
        return 'ईमेल पता';
      default:
        return 'Email Address';
    }
  }

  String get registeredEmailNonChangeable {
    switch (locale.languageCode) {
      case 'ta':
        return 'பதிவுசெய்யப்பட்ட கணக்கு மின்னஞ்சல் (மாற்ற முடியாது)';
      case 'hi':
        return 'पंजीकृत खाता ईमेल (परिवर्तनीय नहीं)';
      default:
        return 'Registered account email (Non-changeable)';
    }
  }

  String get saveProfileChanges {
    switch (locale.languageCode) {
      case 'ta':
        return 'சுயவிவர மாற்றங்களைச் சேமி';
      case 'hi':
        return 'प्रोफ़ाइल परिवर्तन सहेजें';
      default:
        return 'Save Profile Changes';
    }
  }

  String get profileUpdatedSuccessfully {
    switch (locale.languageCode) {
      case 'ta':
        return 'சுயவிவரம் வெற்றிகரமாக புதுப்பிக்கப்பட்டது';
      case 'hi':
        return 'प्रोफ़ाइल सफलतापूर्वक अपडेट की गई';
      default:
        return 'Profile updated successfully';
    }
  }

  String get profileSettings {
    switch (locale.languageCode) {
      case 'ta':
        return 'சுயவிவரம் & அமைப்புகள்';
      case 'hi':
        return 'प्रोफ़ाइल और सेटिंग्स';
      default:
        return 'Profile & Settings';
    }
  }

  String get accountSettings {
    switch (locale.languageCode) {
      case 'ta':
        return 'கணக்கு அமைப்புகள்';
      case 'hi':
        return 'खाता सेटिंग्स';
      default:
        return 'Account Settings';
    }
  }

  String get accountSettingsDesc {
    switch (locale.languageCode) {
      case 'ta':
        return 'முழுப் பெயர், மின்னஞ்சல் மற்றும் பாதுகாப்பு விருப்பத்தேர்வுகளைப் புதுப்பிக்கவும்';
      case 'hi':
        return 'पूरा नाम, ईमेल और सुरक्षा प्राथमिकताएं अपडेट करें';
      default:
        return 'Update full name, email & security preferences';
    }
  }

  String get teamWorkspace {
    switch (locale.languageCode) {
      case 'ta':
        return 'குழு & பணியிடம்';
      case 'hi':
        return 'टीम और कार्यक्षेत्र';
      default:
        return 'Team & Workspace';
    }
  }

  String get teamWorkspaceDesc {
    switch (locale.languageCode) {
      case 'ta':
        return 'PDF ஆவணங்களில் குழு உறுப்பினர்களுடன் இணைந்து பணியாற்றுங்கள்';
      case 'hi':
        return 'PDF दस्तावेज़ों पर टीम के सदस्यों के साथ सहयोग करें';
      default:
        return 'Collaborate with team members on PDF documents';
    }
  }

  String get signaturesStamps {
    switch (locale.languageCode) {
      case 'ta':
        return 'கையொப்பங்கள் & முத்திரைகள்';
      case 'hi':
        return 'हस्ताक्षर और मुहरें';
      default:
        return 'Signatures & Stamps';
    }
  }

  String get signaturesStampsDesc {
    switch (locale.languageCode) {
      case 'ta':
        return 'டிஜிட்டல் கையொப்பங்கள் மற்றும் சான்றிதழ் முத்திரைகளை நிர்வகிக்கவும்';
      case 'hi':
        return 'डिजिटल हस्ताक्षर और प्रमाणपत्र मुहरों का प्रबंधन करें';
      default:
        return 'Manage digital signatures & certificate stamps';
    }
  }

  String get automatedWorkflows {
    switch (locale.languageCode) {
      case 'ta':
        return 'தானியங்கி பணிப்பாய்வுகள்';
      case 'hi':
        return 'स्वचालित वर्कफ़्लो';
      default:
        return 'Automated Workflows';
    }
  }

  String get automatedWorkflowsDesc {
    switch (locale.languageCode) {
      case 'ta':
        return 'தானியங்கி PDF உகப்பாக்க விதிகளை உள்ளமைக்கவும்';
      case 'hi':
        return 'स्वचालित PDF अनुकूलन नियम कॉन्फ़िगर करें';
      default:
        return 'Configure automated PDF optimization rules';
    }
  }

  String get manageSubscription {
    switch (locale.languageCode) {
      case 'ta':
        return 'சந்தாவை நிர்வகி';
      case 'hi':
        return 'सदस्यता प्रबंधित करें';
      default:
        return 'Manage Subscription';
    }
  }

  String get upgradeToPremium {
    switch (locale.languageCode) {
      case 'ta':
        return 'பிரீமியத்திற்கு மேம்படுத்தவும்';
      case 'hi':
        return 'प्रीमियम में अपग्रेड करें';
      default:
        return 'Upgrade to Premium';
    }
  }

  String get paymentHistoryReceipts {
    switch (locale.languageCode) {
      case 'ta':
        return 'கட்டண வரலாறு & ரசீதுகள்';
      case 'hi':
        return 'भुगतान इतिहास और रसीदें';
      default:
        return 'Payment History & Receipts';
    }
  }

  String get localVaultStorageAllocation {
    switch (locale.languageCode) {
      case 'ta':
        return 'உள்ளூர் வால்ட் சேமிப்பக ஒதுக்கீடு';
      case 'hi':
        return 'स्थानीय वॉल्ट स्टोरेज आवंटन';
      default:
        return 'Local Vault Storage Allocation';
    }
  }

  String get cryptographicSecurityPosture {
    switch (locale.languageCode) {
      case 'ta':
        return 'கிரிப்டோகிராஃபிக் பாதுகாப்பு நிலை';
      case 'hi':
        return 'क्रिप्टोग्राफ़िक सुरक्षा स्थिति';
      default:
        return 'Cryptographic Security Posture';
    }
  }

  String get backendApiConnection {
    switch (locale.languageCode) {
      case 'ta':
        return 'பின்தள ஏபிஐ இணைப்பு';
      case 'hi':
        return 'बैकएंड एपीआई कनेक्शन';
      default:
        return 'Backend API Connection';
    }
  }

  String get signOut {
    switch (locale.languageCode) {
      case 'ta':
        return 'வெளியேறு';
      case 'hi':
        return 'साइन आउट';
      default:
        return 'Sign Out';
    }
  }

  String get signOutDesc {
    switch (locale.languageCode) {
      case 'ta':
        return 'கணக்கைத் துண்டித்து உள்ளூர் வால்ட் அமர்வைப் பூட்டவும்';
      case 'hi':
        return 'खाता डिस्कनेक्ट करें और स्थानीय वॉल्ट सत्र लॉक करें';
      default:
        return 'Disconnect account and lock Local Vault session';
    }
  }

  // --- SUBSCRIPTIONS & PLANS ---
  String get comparePlans {
    switch (locale.languageCode) {
      case 'ta':
        return 'அனைத்து திட்டங்களையும் ஒப்பிடுக';
      case 'hi':
        return 'सभी योजनाओं की तुलना करें';
      default:
        return 'Compare All Plans';
    }
  }

  String get upgradeToPro {
    switch (locale.languageCode) {
      case 'ta':
        return 'புரோவுக்கு மேம்படுத்தவும்';
      case 'hi':
        return 'प्रो में अपग्रेड करें';
      default:
        return 'Upgrade to Pro';
    }
  }

  String get currentPlan {
    switch (locale.languageCode) {
      case 'ta':
        return 'தற்போதைய திட்டம்';
      case 'hi':
        return 'वर्तमान योजना';
      default:
        return 'Current Plan';
    }
  }

  String get orderCheckout {
    switch (locale.languageCode) {
      case 'ta':
        return 'ஆர்டர் கட்டணம்';
      case 'hi':
        return 'ऑर्डर चेकआउट';
      default:
        return 'Order Checkout';
    }
  }

  String get payNow {
    switch (locale.languageCode) {
      case 'ta':
        return 'இப்போதே செலுத்துங்கள்';
      case 'hi':
        return 'अभी भुगतान करें';
      default:
        return 'Pay Now';
    }
  }

  // --- DASHBOARD & NAVIGATION ---
  String get dashboard {
    switch (locale.languageCode) {
      case 'ta':
        return 'முகப்புப் பலகை';
      case 'hi':
        return 'डैशबोर्ड';
      default:
        return 'Dashboard';
    }
  }

  String get recentDocuments {
    switch (locale.languageCode) {
      case 'ta':
        return 'சமீபத்திய ஆவணங்கள்';
      case 'hi':
        return 'हाल के दस्तावेज़';
      default:
        return 'Recent Documents';
    }
  }

  String get uploadDocument {
    switch (locale.languageCode) {
      case 'ta':
        return 'ஆவணத்தைப் பதிவேற்றுக';
      case 'hi':
        return 'दस्तावेज़ अपलोड करें';
      default:
        return 'Upload Document';
    }
  }

  String get localVaultUsage {
    switch (locale.languageCode) {
      case 'ta':
        return 'உள்ளூர் பெட்டக பயன்பாடு';
      case 'hi':
        return 'स्थानीय वॉल्ट उपयोग';
      default:
        return 'Local Vault Usage';
    }
  }

  String get noDocumentsFound {
    switch (locale.languageCode) {
      case 'ta':
        return 'ஆவணங்கள் எதுவும் கிடைக்கவில்லை';
      case 'hi':
        return 'कोई दस्तावेज़ नहीं मिला';
      default:
        return 'No documents found';
    }
  }

  String get welcomeBack {
    switch (locale.languageCode) {
      case 'ta':
        return 'மீண்டும் வருக,';
      case 'hi':
        return 'वापसी पर स्वागत है,';
      default:
        return 'Welcome back,';
    }
  }

  String get valuedUser {
    switch (locale.languageCode) {
      case 'ta':
        return 'மதிப்புமிக்க பயனர்';
      case 'hi':
        return 'मान्य उपयोगकर्ता';
      default:
        return 'Valued User';
    }
  }

  String get proBadge => 'PRO';
  String get freeBadge {
    switch (locale.languageCode) {
      case 'ta':
        return 'இலவசம்';
      case 'hi':
        return 'मुफ़्त';
      default:
        return 'FREE';
    }
  }

  String get notifications {
    switch (locale.languageCode) {
      case 'ta':
        return 'அறிவிப்புகள்';
      case 'hi':
        return 'सूचनाएं';
      default:
        return 'Notifications';
    }
  }

  String get viewProfileQuickSettings {
    switch (locale.languageCode) {
      case 'ta':
        return 'சுயவிவரம் & அமைப்புகளைக் காண்க';
      case 'hi':
        return 'प्रोफ़ाइल और सेटिंग्स देखें';
      default:
        return 'View Profile & Quick Settings';
    }
  }

  String get searchPlaceholder {
    switch (locale.languageCode) {
      case 'ta':
        return 'ஆவணங்கள், PDFகள், வரைவுகளைத் தேடுங்கள்...';
      case 'hi':
        return 'दस्तावेज़, PDF, ड्राफ़्ट खोजें...';
      default:
        return 'Search documents, PDFs, drafts...';
    }
  }

  String get tabTools {
    switch (locale.languageCode) {
      case 'ta':
        return 'கருவிகள்';
      case 'hi':
        return 'उपकरण';
      default:
        return 'Tools';
    }
  }

  // --- HERO & QUICK ACTIONS ---
  String get aiAssistantCardTitle {
    switch (locale.languageCode) {
      case 'ta':
        return 'வெர்டெக்ஸ் AI ஆவண உதவியாளர்';
      case 'hi':
        return 'वर्टेक्स AI दस्तावेज़ सहायक';
      default:
        return 'Vertex AI Document Assistant';
    }
  }

  String get aiAssistantCardSubtitle {
    switch (locale.languageCode) {
      case 'ta':
        return 'பக்க மேற்கோள்களுடன் உரையாடல் கேள்வி பதில்';
      case 'hi':
        return 'पेज संदर्भ उद्धरणों के साथ संवादात्मक प्रश्नोत्तरी';
      default:
        return 'Conversational Q&A with page provenance citations';
    }
  }

  String get quickActions {
    switch (locale.languageCode) {
      case 'ta':
        return 'விரைவுச் செயல்கள்';
      case 'hi':
        return 'त्वरित कार्रवाइयां';
      default:
        return 'Quick Actions';
    }
  }

  String get uploadFile {
    switch (locale.languageCode) {
      case 'ta':
        return 'கோப்பைப் பதிவேற்று';
      case 'hi':
        return 'फ़ाइल अपलोड करें';
      default:
        return 'Upload File';
    }
  }

  String get uploadFileSubtitle {
    switch (locale.languageCode) {
      case 'ta':
        return 'PDF அல்லது Word இறக்குமதி செய்';
      case 'hi':
        return 'PDF या Word आयात करें';
      default:
        return 'Import PDF or Word';
    }
  }

  String get imageToPdf {
    switch (locale.languageCode) {
      case 'ta':
        return 'படத்தை PDF ஆக மாற்று';
      case 'hi':
        return 'छवि से PDF';
      default:
        return 'Image to PDF';
    }
  }

  String get imageToPdfSubtitle {
    switch (locale.languageCode) {
      case 'ta':
        return 'புகைப்படங்கள் & கேமராவை ஸ்கேன் செய்';
      case 'hi':
        return 'फ़ोटो और कैमरा स्कैन करें';
      default:
        return 'Scan photos & camera';
    }
  }

  String get newDocument {
    switch (locale.languageCode) {
      case 'ta':
        return 'புதிய ஆவணம்';
      case 'hi':
        return 'नया दस्तावेज़';
      default:
        return 'New Document';
    }
  }

  String get newDocumentSubtitle {
    switch (locale.languageCode) {
      case 'ta':
        return 'A4 ஊடாடும் எடிட்டர்';
      case 'hi':
        return 'A4 इंटरैक्टिव संपादक';
      default:
        return 'A4 interactive editor';
    }
  }

  String get mergePdf {
    switch (locale.languageCode) {
      case 'ta':
        return 'PDF இணைக்க';
      case 'hi':
        return 'PDF मर्ज करें';
      default:
        return 'Merge PDF';
    }
  }

  String get mergePdfSubtitle {
    switch (locale.languageCode) {
      case 'ta':
        return 'சாதனத்திலேயே இணைக்கவும்';
      case 'hi':
        return 'डिवाइस पर संयोजित करें';
      default:
        return 'Combine on-device';
    }
  }

  // --- PDF TOOL CATEGORIES ---
  String get pdfToolCategories {
    switch (locale.languageCode) {
      case 'ta':
        return 'PDF கருவி வகைகள்';
      case 'hi':
        return 'PDF उपकरण श्रेणियां';
      default:
        return 'PDF Tool Categories';
    }
  }

  String viewAllWithCount(int count) {
    switch (locale.languageCode) {
      case 'ta':
        return 'அனைத்தும் ($count)';
      case 'hi':
        return 'सभी देखें ($count)';
      default:
        return 'View All ($count)';
    }
  }

  String get organizePdf {
    switch (locale.languageCode) {
      case 'ta':
        return 'PDF ஒழுங்கமைக்க';
      case 'hi':
        return 'PDF व्यवस्थित करें';
      default:
        return 'Organize PDF';
    }
  }

  String get optimizePdf {
    switch (locale.languageCode) {
      case 'ta':
        return 'PDF உகப்பாக்க';
      case 'hi':
        return 'PDF अनुकूलित करें';
      default:
        return 'Optimize PDF';
    }
  }

  String get convertToPdf {
    switch (locale.languageCode) {
      case 'ta':
        return 'PDF ஆக மாற்ற';
      case 'hi':
        return 'PDF में बदलें';
      default:
        return 'Convert to PDF';
    }
  }

  String get convertFromPdf {
    switch (locale.languageCode) {
      case 'ta':
        return 'PDF இலிருந்து மாற்ற';
      case 'hi':
        return 'PDF से बदलें';
      default:
        return 'Convert from PDF';
    }
  }

  String get editPdf {
    switch (locale.languageCode) {
      case 'ta':
        return 'PDF திருத்த';
      case 'hi':
        return 'PDF संपादित करें';
      default:
        return 'Edit PDF';
    }
  }

  String get pdfSecurity {
    switch (locale.languageCode) {
      case 'ta':
        return 'PDF பாதுகாப்பு';
      case 'hi':
        return 'PDF सुरक्षा';
      default:
        return 'PDF Security';
    }
  }

  String get pdfIntelligence {
    switch (locale.languageCode) {
      case 'ta':
        return 'PDF நுண்ணறிவு';
      case 'hi':
        return 'PDF बुद्धिमत्ता';
      default:
        return 'PDF Intelligence';
    }
  }

  String toolsCount(int count) {
    switch (locale.languageCode) {
      case 'ta':
        return '$count கருவிகள்';
      case 'hi':
        return '$count उपकरण';
      default:
        return '$count Tools';
    }
  }

  String get pdfsFilter {
    switch (locale.languageCode) {
      case 'ta':
        return 'PDFகள்';
      case 'hi':
        return 'PDFs';
      default:
        return 'PDFs';
    }
  }

  String get wordDocsFilter {
    switch (locale.languageCode) {
      case 'ta':
        return 'Word / ஆவணங்கள்';
      case 'hi':
        return 'Word / दस्तावेज़';
      default:
        return 'Word / Docs';
    }
  }

  String filesCount(int count) {
    switch (locale.languageCode) {
      case 'ta':
        return '$count கோப்புகள்';
      case 'hi':
        return '$count फ़ाइलें';
      default:
        return '$count files';
    }
  }

  // --- STORAGE CARDS ---
  String get localVaultStorage {
    switch (locale.languageCode) {
      case 'ta':
        return 'உள்ளூர் வால்ட் சேமிப்பகம்';
      case 'hi':
        return 'स्थानीय वॉल्ट स्टोरेज';
      default:
        return 'Local Vault Storage';
    }
  }

  String get appPrivateDeviceMemory {
    switch (locale.languageCode) {
      case 'ta':
        return 'பயன்பாட்டு-தனியார் சாதன நினைவகம்';
      case 'hi':
        return 'ऐप-निजी डिवाइस मेमोरी';
      default:
        return 'App-Private Device Memory';
    }
  }

  String get refreshStorageInfo {
    switch (locale.languageCode) {
      case 'ta':
        return 'சேமிப்பக தகவலைப் புதுப்பிக்கவும்';
      case 'hi':
        return 'स्टोरेज जानकारी रीफ़्रेश करें';
      default:
        return 'Refresh Storage Information';
    }
  }

  String usedText(String formattedBytes) {
    switch (locale.languageCode) {
      case 'ta':
        return '$formattedBytes பயன்படுத்தப்பட்டது';
      case 'hi':
        return '$formattedBytes उपयोग किया गया';
      default:
        return '$formattedBytes used';
    }
  }

  String percentUsedText(String percent) {
    switch (locale.languageCode) {
      case 'ta':
        return '$percent% பயன்படுத்தப்பட்டது';
      case 'hi':
        return '$percent% उपयोग';
      default:
        return '$percent% used';
    }
  }

  String remainingQuotaText(String formattedBytes) {
    switch (locale.languageCode) {
      case 'ta':
        return '$formattedBytes மீதமுள்ளது';
      case 'hi':
        return '$formattedBytes शेष';
      default:
        return '$formattedBytes remaining';
    }
  }

  String localVaultQuotaLabel(String formattedBytes) {
    switch (locale.languageCode) {
      case 'ta':
        return '$formattedBytes உள்ளூர் வால்ட் ஒதுக்கீடு';
      case 'hi':
        return '$formattedBytes स्थानीय वॉल्ट कोटा';
      default:
        return '$formattedBytes Local Vault quota';
    }
  }

  String pdfCountLabel(int count) {
    switch (locale.languageCode) {
      case 'ta':
        return '$count PDF';
      case 'hi':
        return '$count PDF';
      default:
        return '$count ${count == 1 ? "PDF" : "PDFs"}';
    }
  }

  String wordCountLabel(int count) {
    switch (locale.languageCode) {
      case 'ta':
        return '$count Word ஆவணம்';
      case 'hi':
        return '$count Word दस्तावेज़';
      default:
        return '$count Word ${count == 1 ? "Document" : "Documents"}';
    }
  }

  String get zeroCloudQuotaImpact {
    switch (locale.languageCode) {
      case 'ta':
        return 'மேகக்கணி ஒதுக்கீட்டு பாதிப்பு இல்லை';
      case 'hi':
        return 'शून्य क्लाउड कोटा प्रभाव';
      default:
        return 'Zero Cloud Quota Impact';
    }
  }

  String get usedByVertexDocs {
    switch (locale.languageCode) {
      case 'ta':
        return 'வெர்டெக்ஸ் டாக்ஸ் பயன்படுத்தியது';
      case 'hi':
        return 'वर्टेक्स डॉक्स द्वारा प्रयुक्त';
      default:
        return 'Used by Vertex Docs';
    }
  }

  String get localVaultQuotaExceeded {
    switch (locale.languageCode) {
      case 'ta':
        return 'உள்ளூர் வால்ட் ஒதுக்கீடு நிறைவடைந்தது (100 MB). புதிய ஆவணங்களைச் சேர்க்க பயன்படுத்தப்படாத கோப்புகளை நீக்கவும்.';
      case 'hi':
        return 'स्थानीय वॉल्ट कोटा भर गया है (100 MB)। नए दस्तावेज़ जोड़ने के लिए अप्रयुक्त फ़ाइलें हटाएं।';
      default:
        return 'Local Vault quota reached (100 MB). Please delete unused files to add new documents.';
    }
  }

  String get cloudVaultStorage {
    switch (locale.languageCode) {
      case 'ta':
        return 'மேகக்கணி வால்ட் சேமிப்பகம்';
      case 'hi':
        return 'क्लाउड वॉल्ट स्टोरेज';
      default:
        return 'Cloud Vault Storage';
    }
  }

  String cloudVaultQuotaSubtitle(String plan, String formattedQuota) {
    switch (locale.languageCode) {
      case 'ta':
        return '$plan திட்டம் • $formattedQuota ஒதுக்கீடு';
      case 'hi':
        return '$plan योजना • $formattedQuota कोटा';
      default:
        return '$plan Plan • $formattedQuota Quota';
    }
  }

  String get refreshCloudUsage {
    switch (locale.languageCode) {
      case 'ta':
        return 'மேகக்கணி பயன்பாட்டைப் புதுப்பிக்கவும்';
      case 'hi':
        return 'क्लाउड उपयोग रीफ़्रेश करें';
      default:
        return 'Refresh Cloud Usage';
    }
  }

  String ofQuotaText(String used, String quota) {
    switch (locale.languageCode) {
      case 'ta':
        return '$quota இல் $used';
      case 'hi':
        return '$quota में से $used';
      default:
        return '$used of $quota';
    }
  }

  String cloudDocsCount(int count) {
    switch (locale.languageCode) {
      case 'ta':
        return '$count மேகக்கணி ஆவணங்கள்';
      case 'hi':
        return '$count क्लाउड दस्तावेज़';
      default:
        return '$count Cloud ${count == 1 ? "Doc" : "Docs"}';
    }
  }

  String get getCloudVault5Gb {
    switch (locale.languageCode) {
      case 'ta':
        return 'மேகக்கணி வால்ட் பெறுக • 5 GB';
      case 'hi':
        return 'क्लाउड वॉल्ट प्राप्त करें • 5 GB';
      default:
        return 'Get Cloud Vault • 5 GB';
    }
  }

  String get multiDeviceAccessCloudBackup {
    switch (locale.languageCode) {
      case 'ta':
        return 'பல சாதன அணுகல் & மேகக்கணி காப்புப்பிரதி';
      case 'hi':
        return 'मल्टी-डिवाइस एक्सेस और क्लाउड बैकअप';
      default:
        return 'Multi-device access & cloud backup';
    }
  }

  String get cloudVaultPromoDesc {
    switch (locale.languageCode) {
      case 'ta':
        return 'உங்கள் ஆவணங்களை தனிப்பட்ட மேகக்கணி சேமிப்பகத்தில் காப்புப்பிரதி செய்து, உங்கள் போன், டேப்லெட் மற்றும் கணினியில் எளிதாக அணுகவும்.';
      case 'hi':
        return 'अपने दस्तावेज़ों को निजी क्लाउड स्टोरेज में बैकअप रखें और अपने फ़ोन, टैबलेट और पीसी पर निर्बाध रूप से एक्सेस करें।';
      default:
        return 'Keep your documents backed up in private cloud storage and access them seamlessly across your phone, tablet, and PC.';
    }
  }

  String get proSubscriptionExpired {
    switch (locale.languageCode) {
      case 'ta':
        return 'புரோ சந்தா காலாவதியானது';
      case 'hi':
        return 'प्रो सदस्यता समाप्त हो गई';
      default:
        return 'Pro Subscription Expired';
    }
  }

  String get proSubscriptionExpiredDesc {
    switch (locale.languageCode) {
      case 'ta':
        return 'புதிய மேகக்கணி பதிவேற்றங்கள் இடைநிறுத்தப்பட்டுள்ளன. உங்கள் பழைய கோப்புகள் பாதுகாப்பாக உள்ளன. முழு அணுகலை மீண்டும் பெற புதுப்பிக்கவும்.';
      case 'hi':
        return 'नए क्लाउड अपलोड रोक दिए गए हैं। आपकी सभी मौजूदा क्लाउड फ़ाइलें सुरक्षित हैं। पूर्ण पहुंच फिर से शुरू करने के लिए नवीनीकृत करें।';
      default:
        return 'New cloud uploads are paused. All your existing cloud files are safely preserved. Renew to resume full access.';
    }
  }

  String get renewSubscription {
    switch (locale.languageCode) {
      case 'ta':
        return 'சந்தாவை புதுப்பிக்கவும்';
      case 'hi':
        return 'सदस्यता नवीनीकृत करें';
      default:
        return 'Renew Subscription';
    }
  }

  String get details {
    switch (locale.languageCode) {
      case 'ta':
        return 'விவரங்கள்';
      case 'hi':
        return 'विवरण';
      default:
        return 'Details';
    }
  }

  // --- RECENT DOCUMENTS & EMPTY STATE ---
  String get viewAll {
    switch (locale.languageCode) {
      case 'ta':
        return 'அனைத்தும் காண்க';
      case 'hi':
        return 'सभी देखें';
      default:
        return 'View All';
    }
  }

  String get noDocumentsInVaultYet {
    switch (locale.languageCode) {
      case 'ta':
        return 'வால்ட்டில் இன்னும் ஆவணங்கள் இல்லை';
      case 'hi':
        return 'वॉल्ट में अभी कोई दस्तावेज़ नहीं हैं';
      default:
        return 'No Documents In Vault Yet';
    }
  }

  String get noDocumentsInVaultSubtitle {
    switch (locale.languageCode) {
      case 'ta':
        return 'தொடங்க ஒரு Word வரைவை உருவாக்கவும் அல்லது படங்களை இறக்குமதி செய்யவும்.';
      case 'hi':
        return 'शुरू करने के लिए वर्ड ड्राफ्ट बनाएं या छवियां आयात करें।';
      default:
        return 'Create a Word draft or import images to get started.';
    }
  }

  // --- CREATE OPTIONS MODAL ---
  String get createOrImportDocument {
    switch (locale.languageCode) {
      case 'ta':
        return 'ஆவணத்தை உருவாக்கவும் அல்லது இறக்குமதி செய்யவும்';
      case 'hi':
        return 'दस्तावेज़ बनाएं या आयात करें';
      default:
        return 'Create or Import Document';
    }
  }

  String get chooseHowToInitiate {
    switch (locale.languageCode) {
      case 'ta':
        return 'உங்கள் புதிய ஆவணத்தை எவ்வாறு தொடங்க விரும்புகிறீர்கள் என்பதைத் தேர்வுசெய்க';
      case 'hi':
        return 'चुनें कि आप अपना नया दस्तावेज़ कैसे शुरू करना चाहते हैं';
      default:
        return 'Choose how you would like to initiate your new document';
    }
  }

  String get blankDocument {
    switch (locale.languageCode) {
      case 'ta':
        return 'வெற்று ஆவணம்';
      case 'hi':
        return 'खाली दस्तावेज़';
      default:
        return 'Blank Document';
    }
  }

  String get blankDocumentDesc {
    switch (locale.languageCode) {
      case 'ta':
        return 'வடிவமைக்கப்படாத Word-பாணி A4 காகிதத்தில் தொடங்கவும்';
      case 'hi':
        return 'एक अप्रारूपित वर्ड-शैली A4 पेपर कैनवास से शुरू करें';
      default:
        return 'Start with an unformatted Word-style A4 paper canvas';
    }
  }

  String get fromTemplate {
    switch (locale.languageCode) {
      case 'ta':
        return 'டெம்ப்ளேட்டிலிருந்து';
      case 'hi':
        return 'टेम्पलेट से';
      default:
        return 'From Template';
    }
  }

  String get fromTemplateDesc {
    switch (locale.languageCode) {
      case 'ta':
        return 'தொழில்முறை பயோடேட்டா, திட்ட முன்மொழிவு, கூட்ட குறிப்புகள்';
      case 'hi':
        return 'पेशेवर बायोडाटा, परियोजना प्रस्ताव, बैठक कार्यवृत्त';
      default:
        return 'Professional Resume, Project Proposal, Meeting Minutes';
    }
  }

  String get importExistingFile {
    switch (locale.languageCode) {
      case 'ta':
        return 'இருக்கும் கோப்பை இறக்குமதி செய்';
      case 'hi':
        return 'मौजूदा फ़ाइल आयात करें';
      default:
        return 'Import Existing File';
    }
  }

  String get importExistingFileDesc {
    switch (locale.languageCode) {
      case 'ta':
        return 'உங்கள் போனிலிருந்து PDF, Word அல்லது Text கோப்புகளைத் தேர்ந்தெடுக்கவும்';
      case 'hi':
        return 'अपने फ़ोन से PDF, Word या Text फ़ाइलें चुनें';
      default:
        return 'Select PDF, Word, or Text files from your phone';
    }
  }

  String get scanFromCameraOrGallery {
    switch (locale.languageCode) {
      case 'ta':
        return 'கேமரா அல்லது கேலரியிலிருந்து ஸ்கேன் செய்';
      case 'hi':
        return 'कैमरा या गैलरी से स्कैन करें';
      default:
        return 'Scan from Camera or Gallery';
    }
  }

  String get scanFromCameraOrGalleryDesc {
    switch (locale.languageCode) {
      case 'ta':
        return 'கேமரா அல்லது கேலரி புகைப்படங்களை நேரடியாக A4 PDF ஆவணமாக ஸ்கேன் செய்யவும்';
      case 'hi':
        return 'कैमरा या गैलरी फ़ोटो को सीधे A4 PDF दस्तावेज़ में स्कैन करें';
      default:
        return 'Scan camera or gallery photos directly into an A4 PDF document';
    }
  }

  String get askVertexAiAssistant {
    switch (locale.languageCode) {
      case 'ta':
        return 'வெர்டெக்ஸ் AI உதவியாளரிடம் கேளுங்கள்';
      case 'hi':
        return 'वर्टेक्स AI सहायक से पूछें';
      default:
        return 'Ask Vertex AI Assistant';
    }
  }

  String get askVertexAiAssistantDesc {
    switch (locale.languageCode) {
      case 'ta':
        return 'உங்கள் ஆவணங்களுடன் உரையாட, சுருக்க, மொழிபெயர்க்க மற்றும் கேள்விகளைக் கேட்க';
      case 'hi':
        return 'अपने दस्तावेज़ों से चैट करने, सारांश बनाने, अनुवाद करने और सवाल पूछने के लिए';
      default:
        return 'Chat, summarize, translate, and question your documents';
    }
  }

  // --- PROFILE SCREEN & DETAILS ---
  String get signOutConfirmTitle {
    switch (locale.languageCode) {
      case 'ta':
        return 'வெளியேறவா?';
      case 'hi':
        return 'साइन आउट करें?';
      default:
        return 'Sign Out?';
    }
  }

  String get signOutConfirmMessage {
    switch (locale.languageCode) {
      case 'ta':
        return 'Vertex Docs-லிருந்து நிச்சயமாக வெளியேற விரும்புகிறீர்களா? மறைகுறியாக்கப்பட்ட கோப்புகளை அணுக மீண்டும் உள்நுழைய வேண்டும்.';
      case 'hi':
        return 'क्या आप वाकई Vertex Docs से साइन आउट करना चाहते हैं? एन्क्रिप्टेड फ़ाइलों तक पहुंचने के लिए आपको फिर से लॉग इन करना होगा।';
      default:
        return 'Are you sure you want to sign out of Vertex Docs? You will need to log in again to access encrypted files.';
    }
  }

  String get localVaultAllocation {
    switch (locale.languageCode) {
      case 'ta':
        return 'உள்ளூர் வால்ட் ஒதுக்கீடு';
      case 'hi':
        return 'स्थानीय वॉल्ट आवंटन';
      default:
        return 'Local Vault Allocation';
    }
  }

  String get remainingLocalQuota {
    switch (locale.languageCode) {
      case 'ta':
        return 'மீதமுள்ள உள்ளூர் ஒதுக்கீடு';
      case 'hi':
        return 'शेष स्थानीय कोटा';
      default:
        return 'Remaining Local Quota';
    }
  }

  String get localVaultQuota {
    switch (locale.languageCode) {
      case 'ta':
        return 'உள்ளூர் வால்ட் ஒதுக்கீடு';
      case 'hi':
        return 'स्थानीय वॉल्ट कोटा';
      default:
        return 'Local Vault Quota';
    }
  }

  String get pdfDocuments {
    switch (locale.languageCode) {
      case 'ta':
        return 'PDF ஆவணங்கள்';
      case 'hi':
        return 'PDF दस्तावेज़';
      default:
        return 'PDF Documents';
    }
  }

  String get wordDocumentsAndDrafts {
    switch (locale.languageCode) {
      case 'ta':
        return 'Word ஆவணங்கள் & வரைவுகள்';
      case 'hi':
        return 'Word दस्तावेज़ और ड्राफ़्ट';
      default:
        return 'Word Documents & Drafts';
    }
  }

  String get storageLocation {
    switch (locale.languageCode) {
      case 'ta':
        return 'சேமிப்பக இருப்பிடம்';
      case 'hi':
        return 'स्टोरेज स्थान';
      default:
        return 'Storage Location';
    }
  }

  String get storageLocationSandbox {
    switch (locale.languageCode) {
      case 'ta':
        return 'பயன்பாட்டு ஆவணக் கோப்பகம் (தனிமைப்படுத்தப்பட்ட சாண்ட்பாக்ஸ்)';
      case 'hi':
        return 'ऐप दस्तावेज़ निर्देशिका (पृथक सैंडबॉक्स)';
      default:
        return 'App Documents Directory (Isolated Sandbox)';
    }
  }

  String get cryptographicSecurityStatus {
    switch (locale.languageCode) {
      case 'ta':
        return 'கிரிப்டோகிராஃபிக் பாதுகாப்பு நிலை';
      case 'hi':
        return 'क्रिप्टोग्राफ़िक सुरक्षा स्थिति';
      default:
        return 'Cryptographic Security Status';
    }
  }

  String get transportSecurity {
    switch (locale.languageCode) {
      case 'ta':
        return 'போக்குவரத்து பாதுகாப்பு';
      case 'hi':
        return 'ट्रांसपोर्ट सुरक्षा';
      default:
        return 'Transport Security';
    }
  }

  String get transportSecurityVal => 'Strict REST JSON protocol (TLS)';

  String get authenticationLabel {
    switch (locale.languageCode) {
      case 'ta':
        return 'அங்கீகாரம்';
      case 'hi':
        return 'प्रमाणीकरण';
      default:
        return 'Authentication';
    }
  }

  String get authenticationVal {
    switch (locale.languageCode) {
      case 'ta':
        return '15 நிமிட காலாவதியுடன் கூடிய JWT அணுகல் டோக்கன்';
      case 'hi':
        return '15 मिनट की समाप्ति के साथ JWT एक्सेस टोकन';
      default:
        return 'JWT Access Token with 15-min expiry';
    }
  }

  String get tokenStorage {
    switch (locale.languageCode) {
      case 'ta':
        return 'டோக்கன் சேமிப்பகம்';
      case 'hi':
        return 'टोकन संग्रहण';
      default:
        return 'Token Storage';
    }
  }

  String get tokenStorageVal => 'SHA-256 hashed refresh token in PostgreSQL';

  String get localStorageLabel {
    switch (locale.languageCode) {
      case 'ta':
        return 'உள்ளூர் சேமிப்பகம்';
      case 'hi':
        return 'स्थानीय संग्रहण';
      default:
        return 'Local Storage';
    }
  }

  String get localStorageVal => 'Flutter Secure Storage / Keystore';

  String get databasePrinciple {
    switch (locale.languageCode) {
      case 'ta':
        return 'தரவுத்தளக் கோட்பாடு';
      case 'hi':
        return 'डेटाबेस सिद्धांत';
      default:
        return 'Database Principle';
    }
  }

  String get databasePrincipleVal => 'Least-privilege role vertex_docs_app';

  String get serverConnectivitySettings {
    switch (locale.languageCode) {
      case 'ta':
        return 'சர்வர் இணைப்பு அமைப்புகள்';
      case 'hi':
        return 'सर्वर कनेक्टिविटी सेटिंग्स';
      default:
        return 'Server Connectivity Settings';
    }
  }

  String get vertexDocsProPromo => 'Vertex Docs Pro';

  String get unlockCloudVaultPromo {
    switch (locale.languageCode) {
      case 'ta':
        return '5 GB மேகக்கணி வால்ட் & பல சாதன ஒத்திசைவைத் திறக்கவும்';
      case 'hi':
        return '5 जीबी क्लाउड वॉल्ट और मल्टी-डिवाइस सिंक अनलॉक करें';
      default:
        return 'Unlock 5 GB Cloud Vault & Multi-Device Sync';
    }
  }

  String get upgrade {
    switch (locale.languageCode) {
      case 'ta':
        return 'மேம்படுத்து';
      case 'hi':
        return 'अपग्रेड';
      default:
        return 'Upgrade';
    }
  }

  String get billingCycleDesc {
    switch (locale.languageCode) {
      case 'ta':
        return 'பில்லிங் சுழற்சி, விலைப்பட்டியல்கள் & திட்ட விவரங்களைக் காண்க';
      case 'hi':
        return 'बिलिंग चक्र, चालान और योजना विवरण देखें';
      default:
        return 'View billing cycle, invoices & plan details';
    }
  }

  String get comparePlansDesc {
    switch (locale.languageCode) {
      case 'ta':
        return 'திட்டங்களை ஒப்பிட்டு 5 GB மேகக்கணி வால்ட்டை செயல்படுத்தவும்';
      case 'hi':
        return 'योजनाओं की तुलना करें और 5 जीबी क्लाउड वॉल्ट सक्रिय करें';
      default:
        return 'Compare plans & activate 5 GB cloud vault';
    }
  }

  String get paymentHistoryDesc {
    switch (locale.languageCode) {
      case 'ta':
        return 'ரேஸர்பே பரிவர்த்தனைகள், நிலை மற்றும் ரசீதுகளைக் காண்க';
      case 'hi':
        return 'रेज़रपे लेनदेन, स्थिति और रसीदें देखें';
      default:
        return 'View Razorpay transactions, status and receipts';
    }
  }

  String usedOfDeviceQuota(String used) {
    switch (locale.languageCode) {
      case 'ta':
        return '100 MiB சாதன ஒதுக்கீட்டில் $used பயன்படுத்தப்பட்டது';
      case 'hi':
        return '100 MiB डिवाइस कोटे में से $used उपयोग किया गया';
      default:
        return '$used used of 100 MiB device quota';
    }
  }

  String get securityPostureDesc {
    switch (locale.languageCode) {
      case 'ta':
        return 'AES-256 குறியாக்கம், TLS போக்குவரத்து & பங்கு தனிமைப்படுத்தல்';
      case 'hi':
        return 'AES-256 एन्क्रिप्शन, TLS ट्रांसपोर्ट और रोल आइसोलेशन';
      default:
        return 'AES-256 encryption, TLS transport & role isolation';
    }
  }

  String get backendApiDesc {
    switch (locale.languageCode) {
      case 'ta':
        return 'சர்வர் நுழைவாயில் இணைப்பை உள்ளமைக்கவும் அல்லது சோதிக்கவும்';
      case 'hi':
        return 'सर्वर गेटवे कनेक्टिविटी को कॉन्फ़िगर या परीक्षण करें';
      default:
        return 'Configure or test server gateway connectivity';
    }
  }

  // --- EDIT PROFILE ---
  String get selectProfileAvatar {
    switch (locale.languageCode) {
      case 'ta':
        return 'சுயவிவர அவதாரத்தைத் தேர்ந்தெடுக்கவும்';
      case 'hi':
        return 'प्रोफ़ाइल अवतार चुनें';
      default:
        return 'Select Profile Avatar';
    }
  }

  String get resetToDefaultInitials {
    switch (locale.languageCode) {
      case 'ta':
        return 'இயல்புநிலை முதலெழுத்துக்களுக்கு மீட்டமை';
      case 'hi':
        return 'डिफ़ॉल्ट आद्याक्षरों पर रीसेट करें';
      default:
        return 'Reset to Default Initials';
    }
  }

  String get pleaseEnterFullName {
    switch (locale.languageCode) {
      case 'ta':
        return 'உங்கள் முழுப் பெயரை உள்ளிடவும்';
      case 'hi':
        return 'कृपया अपना पूरा नाम दर्ज करें';
      default:
        return 'Please enter your full name';
    }
  }

  String failedToUpdateProfile(String error) {
    switch (locale.languageCode) {
      case 'ta':
        return 'சுயவிவரத்தைப் புதுப்பிப்பதில் தோல்வி: $error';
      case 'hi':
        return 'प्रोफ़ाइल अपडेट करने में विफल: $error';
      default:
        return 'Failed to update profile: $error';
    }
  }

  // --- ACCOUNT SETTINGS ---
  String get profileInformation {
    switch (locale.languageCode) {
      case 'ta':
        return 'சுயவிவரத் தகவல்';
      case 'hi':
        return 'प्रोफ़ाइल जानकारी';
      default:
        return 'Profile Information';
    }
  }

  String get securityAndPrivacy {
    switch (locale.languageCode) {
      case 'ta':
        return 'பாதுகாப்பு & தனியுரிமை';
      case 'hi':
        return 'सुरक्षा और गोपनीयता';
      default:
        return 'Security & Privacy';
    }
  }

  String get changePassword {
    switch (locale.languageCode) {
      case 'ta':
        return 'கடவுச்சொல்லை மாற்றவும்';
      case 'hi':
        return 'पासवर्ड बदलें';
      default:
        return 'Change Password';
    }
  }

  String get changePasswordDesc {
    switch (locale.languageCode) {
      case 'ta':
        return 'பழைய கடவுச்சொல்லை சரிபார்த்து புதிய கடவுச்சொல்லை அமைக்கவும்';
      case 'hi':
        return 'पुराने पासवर्ड की पुष्टि करें और नया पासवर्ड सेट करें';
      default:
        return 'Verify old password & set new password';
    }
  }

  String get activeDevicesAndSessions {
    switch (locale.languageCode) {
      case 'ta':
        return 'செயலில் உள்ள சாதனங்கள் & அமர்வுகள்';
      case 'hi':
        return 'सक्रिय डिवाइस और सत्र';
      default:
        return 'Active Devices & Sessions';
    }
  }

  String get activeDevicesDesc {
    switch (locale.languageCode) {
      case 'ta':
        return 'உள்நுழைந்துள்ள தொலைபேசிகளை ஆய்வு செய்து இழந்த டோக்கன்களை ரத்துசெய்யவும்';
      case 'hi':
        return 'लॉग इन किए गए फ़ोन का निरीक्षण करें और खोए हुए टोकन रद्द करें';
      default:
        return 'Inspect logged in phones and revoke lost tokens';
    }
  }

  String get localStorageAndCache {
    switch (locale.languageCode) {
      case 'ta':
        return 'உள்ளூர் சேமிப்பகம் & தற்காலிக நினைவகம்';
      case 'hi':
        return 'स्थानीय संग्रहण और कैश';
      default:
        return 'Local Storage & Cache';
    }
  }

  String get localVaultUsed {
    switch (locale.languageCode) {
      case 'ta':
        return 'பயன்படுத்தப்பட்ட உள்ளூர் வால்ட்';
      case 'hi':
        return 'प्रयुक्त स्थानीय वॉल्ट';
      default:
        return 'Local Vault Used';
    }
  }

  String get totalDocuments {
    switch (locale.languageCode) {
      case 'ta':
        return 'மொத்த ஆவணங்கள்';
      case 'hi':
        return 'कुल दस्तावेज़';
      default:
        return 'Total Documents';
    }
  }

  String get refreshStorageMetrics {
    switch (locale.languageCode) {
      case 'ta':
        return 'சேமிப்பக அளவீடுகளைப் புதுப்பிக்கவும்';
      case 'hi':
        return 'स्टोरेज मेट्रिक्स रीफ़्रेश करें';
      default:
        return 'Refresh Storage Metrics';
    }
  }

  String get metricsRefreshed {
    switch (locale.languageCode) {
      case 'ta':
        return 'உள்ளூர் வால்ட் அளவீடுகள் புதுப்பிக்கப்பட்டன.';
      case 'hi':
        return 'स्थानीय वॉल्ट मेट्रिक्स रीफ़्रेश हो गए।';
      default:
        return 'Local Vault metrics refreshed.';
    }
  }

  // --- ACCOUNT SECURITY SCREEN ---
  String get securityAndPassword {
    switch (locale.languageCode) {
      case 'ta':
        return 'பாதுகாப்பு & கடவுச்சொல்';
      case 'hi':
        return 'सुरक्षा और पासवर्ड';
      default:
        return 'Security & Password';
    }
  }

  String get changeAccountPassword {
    switch (locale.languageCode) {
      case 'ta':
        return 'கணக்கு கடவுச்சொல்லை மாற்றவும்';
      case 'hi':
        return 'खाता पासवर्ड बदलें';
      default:
        return 'Change Account Password';
    }
  }

  String get changePasswordInstructions {
    switch (locale.languageCode) {
      case 'ta':
        return 'புதிய 8+ எழுத்துரு கடவுச்சொல்லை அமைக்க தற்போதைய கடவுச்சொல்லை உள்ளிடவும்.';
      case 'hi':
        return 'नया 8+ वर्णों का पासवर्ड सेट करने के लिए अपना वर्तमान पासवर्ड दर्ज करें।';
      default:
        return 'Enter your current password to set a new 8+ character password.';
    }
  }

  String get currentPassword {
    switch (locale.languageCode) {
      case 'ta':
        return 'தற்போதைய கடவுச்சொல்';
      case 'hi':
        return 'वर्तमान पासवर्ड';
      default:
        return 'Current Password';
    }
  }

  String get newPassword {
    switch (locale.languageCode) {
      case 'ta':
        return 'புதிய கடவுச்சொல்';
      case 'hi':
        return 'नया पासवर्ड';
      default:
        return 'New Password';
    }
  }

  String get confirmNewPassword {
    switch (locale.languageCode) {
      case 'ta':
        return 'புதிய கடவுச்சொல்லை உறுதிப்படுத்தவும்';
      case 'hi':
        return 'नए पासवर्ड की पुष्टि करें';
      default:
        return 'Confirm New Password';
    }
  }

  String get updatePassword {
    switch (locale.languageCode) {
      case 'ta':
        return 'கடவுச்சொல்லைப் புதுப்பிக்கவும்';
      case 'hi':
        return 'पासवर्ड अपडेट करें';
      default:
        return 'Update Password';
    }
  }

  String get passwordChangedSuccess {
    switch (locale.languageCode) {
      case 'ta':
        return 'கடவுச்சொல் வெற்றிகரமாக மாற்றப்பட்டது.';
      case 'hi':
        return 'पासवर्ड सफलतापूर्वक बदल दिया गया।';
      default:
        return 'Password changed successfully.';
    }
  }

  String get passwordsDoNotMatch {
    switch (locale.languageCode) {
      case 'ta':
        return 'கடவுச்சொற்கள் பொருந்தவில்லை';
      case 'hi':
        return 'पासवर्ड मेल नहीं खाते';
      default:
        return 'Passwords do not match';
    }
  }

  String get passwordTooShort {
    switch (locale.languageCode) {
      case 'ta':
        return 'கடவுச்சொல் குறைந்தது 8 எழுத்துக்கள் இருக்க வேண்டும்';
      case 'hi':
        return 'पासवर्ड कम से कम 8 वर्णों का होना चाहिए';
      default:
        return 'Password must be at least 8 characters';
    }
  }

  String get pleaseEnterCurrentPassword {
    switch (locale.languageCode) {
      case 'ta':
        return 'தற்போதைய கடவுச்சொல்லை உள்ளிடவும்';
      case 'hi':
        return 'कृपया वर्तमान पासवर्ड दर्ज करें';
      default:
        return 'Please enter current password';
    }
  }

  String get pleaseEnterNewPassword {
    switch (locale.languageCode) {
      case 'ta':
        return 'புதிய கடவுச்சொல்லை உள்ளிடவும்';
      case 'hi':
        return 'कृपया नया पासवर्ड दर्ज करें';
      default:
        return 'Please enter new password';
    }
  }

  String get biometricLock {
    switch (locale.languageCode) {
      case 'ta':
        return 'பயோமெட்ரிக் பூட்டு';
      case 'hi':
        return 'बायोमेट्रिक लॉक';
      default:
        return 'Biometric Lock';
    }
  }

  String get requireBiometricConfirmation {
    switch (locale.languageCode) {
      case 'ta':
        return 'பயன்பாட்டை அணுக பயோமெட்ரிக் உறுதிப்படுத்தல் தேவை';
      case 'hi':
        return 'ऐप तक पहुंचने के लिए बायोमेट्रिक पुष्टि आवश्यक है';
      default:
        return 'Require biometric confirmation to access app';
    }
  }

  String get biometricsUnavailable {
    switch (locale.languageCode) {
      case 'ta':
        return 'சாதனத்தில் பயோமெட்ரிக்ஸ் கிடைக்கவில்லை அல்லது பதிவு செய்யப்படவில்லை';
      case 'hi':
        return 'डिवाइस पर बायोमेट्रिक्स अनुपलब्ध या नामांकित नहीं है';
      default:
        return 'Biometrics unavailable or not enrolled on device';
    }
  }

  String get deviceSessions {
    switch (locale.languageCode) {
      case 'ta':
        return 'சாதன அமர்வுகள்';
      case 'hi':
        return 'डिवाइस सत्र';
      default:
        return 'Device Sessions';
    }
  }

  String get manageActiveLogins {
    switch (locale.languageCode) {
      case 'ta':
        return 'செயலில் உள்ள உள்நுழைவுகளை நிர்வகிக்கவும் & இழந்த சாதனங்களை ரத்துசெய்யவும்';
      case 'hi':
        return 'सक्रिय लॉगिन प्रबंधित करें और खोए हुए डिवाइस रद्द करें';
      default:
        return 'Manage active logins & revoke lost devices';
    }
  }

  String get dangerZone {
    switch (locale.languageCode) {
      case 'ta':
        return 'ஆபத்து மண்டலம்';
      case 'hi':
        return 'खतरे का क्षेत्र';
      default:
        return 'Danger Zone';
    }
  }

  String get dangerZoneWarning {
    switch (locale.languageCode) {
      case 'ta':
        return 'உங்கள் கணக்கு மற்றும் ஆவண சாவிகளின் நிரந்தர நீக்கம். நீக்கப்பட்ட பிறகு, கோப்புகளை மீட்டெடுக்க முடியாது.';
      case 'hi':
        return 'आपके खाते और दस्तावेज़ कुंजियों को स्थायी रूप से हटाना। एक बार हटाने के बाद, फ़ाइलें पुनर्प्राप्त नहीं की जा सकतीं।';
      default:
        return 'Permanent deletion of your account and document keys. Once deleted, files cannot be recovered.';
    }
  }

  String get deleteAccountAndVault {
    switch (locale.languageCode) {
      case 'ta':
        return 'கணக்கு & வால்ட் தரவை நீக்கு';
      case 'hi':
        return 'खाता और वॉल्ट डेटा हटाएं';
      default:
        return 'Delete Account & Vault Data';
    }
  }

  String get deleteAccountTitle {
    switch (locale.languageCode) {
      case 'ta':
        return 'கணக்கை நீக்கவா?';
      case 'hi':
        return 'खाता हटाएं?';
      default:
        return 'Delete Account?';
    }
  }

  String get deleteAccountIrreversible {
    switch (locale.languageCode) {
      case 'ta':
        return 'இந்த செயல் மாற்ற முடியாதது. உங்கள் மறைகுறியாக்கப்பட்ட அனைத்து ஆவணங்கள், கையொப்பங்கள், தானியங்கி பணிப்பாய்வுகள் மற்றும் வால்ட் சாவிகள் நிரந்தரமாக அழிக்கப்படும்.';
      case 'hi':
        return 'यह कार्रवाई अपरिवर्तनीय है। आपके सभी एन्क्रिप्टेड दस्तावेज़, हस्ताक्षर, स्वचालित वर्कफ़्लो और वॉल्ट कुंजियां स्थायी रूप से मिटा दी जाएंगी।';
      default:
        return 'This action is irreversible. All your encrypted documents, signatures, automated workflows, and vault keys will be permanently erased.';
    }
  }

  String get typeDeleteToConfirm {
    switch (locale.languageCode) {
      case 'ta':
        return 'உறுதிப்படுத்த கீழே "DELETE" என தட்டச்சு செய்க:';
      case 'hi':
        return 'पुष्टि करने के लिए नीचे "DELETE" टाइप करें:';
      default:
        return 'Type "DELETE" below to confirm:';
    }
  }

  String get confirmDelete {
    switch (locale.languageCode) {
      case 'ta':
        return 'நீக்குதலை உறுதிசெய்';
      case 'hi':
        return 'हटाने की पुष्टि करें';
      default:
        return 'Confirm Delete';
    }
  }

  // --- ACTIVE SESSIONS SCREEN ---
  String get activeSessionsAndDevices {
    switch (locale.languageCode) {
      case 'ta':
        return 'செயலில் உள்ள அமர்வுகள் & சாதனங்கள்';
      case 'hi':
        return 'सक्रिय सत्र और उपकरण';
      default:
        return 'Active Sessions & Devices';
    }
  }

  String get refreshSessions {
    switch (locale.languageCode) {
      case 'ta':
        return 'அமர்வுகளைப் புதுப்பிக்கவும்';
      case 'hi':
        return 'सत्र रीफ़्रेश करें';
      default:
        return 'Refresh Sessions';
    }
  }

  String get sessionIsolationGuarantee {
    switch (locale.languageCode) {
      case 'ta':
        return 'அமர்வு தனிமைப்படுத்தல் உத்தரவாதம்';
      case 'hi':
        return 'सत्र पृथक्करण गारंटी';
      default:
        return 'Session Isolation Guarantee';
    }
  }

  String get sessionIsolationDesc {
    switch (locale.languageCode) {
      case 'ta':
        return 'ஒவ்வொரு அமர்வும் கிரிப்டோகிராஃபிக் டோக்கன் சுழற்சி மற்றும் PostgreSQL சால்ட் ஹாஷிங் மூலம் பாதுகாக்கப்படுகிறது.';
      case 'hi':
        return 'प्रत्येक सत्र क्रिप्टोग्राफ़िक टोकन रोटेशन और PostgreSQL सॉल्ट हैशिंग द्वारा सुरक्षित है।';
      default:
        return 'Each session is protected by cryptographic token rotation and PostgreSQL salt hashing.';
    }
  }

  String loggedInDevices(int count) {
    switch (locale.languageCode) {
      case 'ta':
        return 'உள்நுழைந்துள்ள சாதனங்கள் ($count)';
      case 'hi':
        return 'लॉग इन किए गए डिवाइस ($count)';
      default:
        return 'LOGGED IN DEVICES ($count)';
    }
  }

  String get noActiveSessionsFound {
    switch (locale.languageCode) {
      case 'ta':
        return 'செயலில் உள்ள அமர்வுகள் எதுவும் கிடைக்கவில்லை.';
      case 'hi':
        return 'कोई सक्रिय सत्र नहीं मिला।';
      default:
        return 'No active sessions found.';
    }
  }

  String get thisDevice {
    switch (locale.languageCode) {
      case 'ta':
        return 'இந்த சாதனம்';
      case 'hi':
        return 'यह डिवाइस';
      default:
        return 'THIS DEVICE';
    }
  }

  String get revokeSessionTitle {
    switch (locale.languageCode) {
      case 'ta':
        return 'அமர்வை ரத்துசெய்யவா?';
      case 'hi':
        return 'सत्र रद्द करें?';
      default:
        return 'Revoke Session?';
    }
  }

  String revokeSessionConfirmMessage(String deviceInfo) {
    switch (locale.languageCode) {
      case 'ta':
        return '"$deviceInfo" சாதனத்திலிருந்து நிச்சயமாக வெளியேற விரும்புகிறீர்களா? அந்த சாதனத்தில் சேமிக்கப்படாத மாற்றங்கள் பூட்டப்படும்.';
      case 'hi':
        return 'क्या आप वाकई "$deviceInfo" को लॉग आउट करना चाहते हैं? उस डिवाइस पर कोई भी बिना सहेजा गया संपादन लॉक हो जाएगा।';
      default:
        return 'Are you sure you want to log out "$deviceInfo"? Any unsaved edits on that device will be locked.';
    }
  }

  String get revoke {
    switch (locale.languageCode) {
      case 'ta':
        return 'ரத்துசெய்';
      case 'hi':
        return 'रद्द करें';
      default:
        return 'Revoke';
    }
  }

  String get logOutAllOtherDevices {
    switch (locale.languageCode) {
      case 'ta':
        return 'மற்ற அனைத்து சாதனங்களிலிருந்தும் வெளியேறு';
      case 'hi':
        return 'अन्य सभी डिवाइसों से लॉग आउट करें';
      default:
        return 'Log Out All Other Devices';
    }
  }

  String get logOutAllDevicesTitle {
    switch (locale.languageCode) {
      case 'ta':
        return 'அனைத்து சாதனங்களிலிருந்தும் வெளியேறவா?';
      case 'hi':
        return 'सभी डिवाइसों से लॉग आउट करें?';
      default:
        return 'Log Out All Devices?';
    }
  }

  String get logOutAllDevicesMessage {
    switch (locale.languageCode) {
      case 'ta':
        return 'இது உங்கள் போன்கள், டேப்லெட்டுகள் மற்றும் கணினிகள் முழுவதும் உள்ள ஒவ்வொரு செயலில் உள்ள அமர்வையும் முடித்துவிடும். நீங்கள் மீண்டும் உள்நுழைய வேண்டும்.';
      case 'hi':
        return 'यह आपके सभी फ़ोन, टैबलेट और कंप्यूटरों पर प्रत्येक सक्रिय सत्र को समाप्त कर देगा। आपको दोबारा लॉग इन करना होगा।';
      default:
        return 'This will terminate every active session across all your phones, tablets, and computers. You will need to log back in.';
    }
  }

  String get logOutAll {
    switch (locale.languageCode) {
      case 'ta':
        return 'அனைத்திலிருந்தும் வெளியேறு';
      case 'hi':
        return 'सभी से लॉग आउट करें';
      default:
        return 'Log Out All';
    }
  }

  // --- SERVER CONFIG DIALOG ---
  String get backendConnectivity {
    switch (locale.languageCode) {
      case 'ta':
        return 'பின்தள இணைப்பு';
      case 'hi':
        return 'बैकएंड कनेक्टिविटी';
      default:
        return 'Backend Connectivity';
    }
  }

  String get configureConnectionToServer {
    switch (locale.languageCode) {
      case 'ta':
        return 'வெர்டெக்ஸ் டாக்ஸ் சர்வருக்கான இணைப்பை உள்ளமைக்கவும்';
      case 'hi':
        return 'वर्टेक्स डॉक्स सर्वर से कनेक्शन कॉन्फ़िगर करें';
      default:
        return 'Configure connection to Vertex Docs server';
    }
  }

  String get activeConfiguration {
    switch (locale.languageCode) {
      case 'ta':
        return 'செயலில் உள்ள கட்டமைப்பு';
      case 'hi':
        return 'सक्रिय कॉन्फ़िगरेशन';
      default:
        return 'Active Configuration';
    }
  }

  String get draftConfiguration {
    switch (locale.languageCode) {
      case 'ta':
        return 'வரைவு கட்டமைப்பு';
      case 'hi':
        return 'ड्राफ़्ट कॉन्फ़िगरेशन';
      default:
        return 'Draft Configuration';
    }
  }

  String get selectConnectionMode {
    switch (locale.languageCode) {
      case 'ta':
        return 'இணைப்பு பயன்முறையைத் தேர்ந்தெடுக்கவும்:';
      case 'hi':
        return 'कनेक्शन मोड चुनें:';
      default:
        return 'Select Connection Mode:';
    }
  }

  String get testConnection {
    switch (locale.languageCode) {
      case 'ta':
        return 'இணைப்பைச் சோதி';
      case 'hi':
        return 'कनेक्शन जांचें';
      default:
        return 'Test Connection';
    }
  }

  String get saveAndApply {
    switch (locale.languageCode) {
      case 'ta':
        return 'சேமித்து செயல்படுத்து';
      case 'hi':
        return 'सहेजें और लागू करें';
      default:
        return 'Save & Apply';
    }
  }

  String get retryConnection {
    switch (locale.languageCode) {
      case 'ta':
        return 'மீண்டும் முயற்சிக்கவும்';
      case 'hi':
        return 'पुनः प्रयास करें';
      default:
        return 'Retry Connection';
    }
  }

  String get backendRunning {
    switch (locale.languageCode) {
      case 'ta':
        return 'பின்தளம் இயங்குகிறது';
      case 'hi':
        return 'बैकएंड चालू है';
      default:
        return 'Backend Running';
    }
  }

  String get backendNotRunning {
    switch (locale.languageCode) {
      case 'ta':
        return 'பின்தளம் இயங்கவில்லை';
      case 'hi':
        return 'बैकएंड बंद है';
      default:
        return 'Backend Not Running';
    }
  }

  String get databaseConnected {
    switch (locale.languageCode) {
      case 'ta':
        return 'தரவுத்தளம் இணைக்கப்பட்டது';
      case 'hi':
        return 'डेटाबेस कनेक्टेड';
      default:
        return 'Database Connected';
    }
  }

  String get databaseUnavailable {
    switch (locale.languageCode) {
      case 'ta':
        return 'தரவுத்தளம் கிடைக்கவில்லை';
      case 'hi':
        return 'डेटाबेस अनुपलब्ध';
      default:
        return 'Database Unavailable';
    }
  }

  String get adbReverseConfigured {
    switch (locale.languageCode) {
      case 'ta':
        return 'ADB ரிவர்ஸ் செயலில் உள்ளது';
      case 'hi':
        return 'ADB रिवर्स सक्रिय';
      default:
        return 'ADB Reverse Configured';
    }
  }

  String get adbReverseMissing {
    switch (locale.languageCode) {
      case 'ta':
        return 'ADB ரிவர்ஸ் இணைக்கப்படவில்லை';
      case 'hi':
        return 'ADB रिवर्स गायब';
      default:
        return 'ADB Reverse Missing';
    }
  }

  String get lastHealthCheck {
    switch (locale.languageCode) {
      case 'ta':
        return 'கடைசி சோதனை';
      case 'hi':
        return 'अंतिम जांच';
      default:
        return 'Last Health Check';
    }
  }

  String get responseTime {
    switch (locale.languageCode) {
      case 'ta':
        return 'மறுமொழி நேரம்';
      case 'hi':
        return 'प्रतिक्रिया समय';
      default:
        return 'Response Time';
    }
  }

  // --- AI FEATURES ---
  String get vertexAiAssistant {
    switch (locale.languageCode) {
      case 'ta':
        return 'வெர்டெக்ஸ் AI உதவியாளர்';
      case 'hi':
        return 'वर्टेक्स एआई सहायक';
      default:
        return 'Vertex AI Assistant';
    }
  }

  String get askDocumentQuestion {
    switch (locale.languageCode) {
      case 'ta':
        return 'உங்கள் ஆவணங்களைப் பற்றி கேளுங்கள்...';
      case 'hi':
        return 'अपने दस्तावेज़ों के बारे में पूछें...';
      default:
        return 'Ask a question about your documents...';
    }
  }
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) {
    return ['en', 'ta', 'hi'].contains(locale.languageCode);
  }

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(AppLocalizations(locale));
  }

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

/// Extension on [BuildContext] for ergonomic string resolution: `context.l10n.appName`
extension AppLocalizationsX on BuildContext {
  AppLocalizations get l10n => AppLocalizations.of(this);
}
