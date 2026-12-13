/// Central configuration for legal documents and compliance switches.
class LegalConfig {
  /// CRITICAL SAFETY SWITCH:
  /// Set to true ONLY when legal counsel and management have reviewed,
  /// finalized, and authorized publication of production legal documents.
  /// When false, all legal screens display prominent draft watermarks and warnings.
  // ignore: constant_identifier_names
  static const bool LEGAL_DOCUMENTS_APPROVED = false;

  /// Current semantic version of the Terms of Service.
  /// Carries a '-draft' suffix when unapproved to prevent treating draft texts as binding production contracts.
  static const String termsVersion = LEGAL_DOCUMENTS_APPROVED
      ? '1.0.0'
      : '1.0.0-draft';

  /// Current semantic version of the Privacy Notice.
  /// Carries a '-draft' suffix when unapproved to prevent treating draft texts as binding production notices.
  static const String privacyPolicyVersion = LEGAL_DOCUMENTS_APPROVED
      ? '1.0.0'
      : '1.0.0-draft';

  /// Draft disclaimer banner text displayed when documents are not approved.
  static const String draftBannerText =
      'DRAFT FOR AUDIT REVIEW - NOT A PRODUCTION CONTRACT';

  /// Notice displayed to users when legal documents are in draft review.
  static const String draftNoticeDetails =
      'These documents are staged for privacy & security architecture audit review. '
      'They do not constitute a final binding contract until formally approved and published.';

  /// Warning displayed on registration screen when documents are in draft review.
  static const String registrationDraftNotice =
      'Pre-Release Evaluation: Final production legal documents are currently pending approval. '
      'Creating an account during this evaluation phase is for testing and audit purposes only.';
}
