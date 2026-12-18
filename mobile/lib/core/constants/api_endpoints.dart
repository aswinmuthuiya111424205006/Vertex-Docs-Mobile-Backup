import '../config/api_config.dart';

class ApiEndpoints {
  // Configurable base URL with centralized ApiConfig
  static String getDefaultBaseUrl() => ApiConfig.baseUrl;

  // Authentication endpoints implemented in backend
  static const String sendRegistrationOtp = '/auth/email-otp/send';
  static const String verifyRegistrationOtp = '/auth/email-otp/verify';
  static const String register = '/auth/register';
  static const String login = '/auth/login';
  static const String googleAuth = '/auth/google';
  static const String refresh = '/auth/refresh';
  static const String logout = '/auth/logout';
  static const String heartbeat = '/auth/heartbeat';
  static const String me = '/auth/me';
  static const String forgotPassword = '/auth/forgot-password';
  static const String verifyResetOtp = '/auth/verify-reset-otp';
  static const String resetPassword = '/auth/reset-password';
  static const String securityStatus = '/auth/security/status';
  static const String mfaEnroll = '/auth/mfa/enroll';
  static const String mfaVerify = '/auth/mfa/verify';
  static const String mfaUnenroll = '/auth/mfa/unenroll';
  static const String cloudAiConsent = '/auth/consent/cloud-ai';

  // System Health & Storage Quota
  static const String health = '/health';
  static const String storageUsage = '/storage/usage';

  // Subscription Management
  static const String subscription = '/subscription';
  static const String subscriptionPlans = '/subscription/plans';
  static const String subscriptionCheckout = '/subscription/checkout';
  static const String subscriptionVerify = '/subscription/verify';
  static const String subscriptionCancel = '/subscription/cancel';
  static const String subscriptionHistory = '/subscription/history';

  // Razorpay Payments
  static const String paymentCreateOrder = '/payments/create-order';
  static const String paymentVerify = '/payments/verify';
  static const String paymentHistory = '/payments/history';
  static String paymentDetail(String id) => '/payments/$id';

  // Document Management
  static const String documents = '/documents';
  static const String uploadDocument = '/documents/upload';
  static const String uploadTicket = '/documents/upload-ticket';
  static const String confirmUpload = '/documents/confirm-upload';
  static const String mergeDocuments = '/documents/merge';
  static String documentDetail(String id) => '/documents/$id';
  static String downloadDocument(String id) => '/documents/$id/download';

  // AI Document Assistant (Phase 2 & Phase 3)
  static const String aiConversations = '/ai/conversations';
  static String aiConversation(String id) => '/ai/conversations/$id';
  static String aiMessages(String conversationId) =>
      '/ai/conversations/$conversationId/messages';
  static String aiIngestDocument(String id) => '/ai/documents/$id/ingest';
  static String aiJob(String jobId) => '/ai/jobs/$jobId';

  // Phase 6: AI PDF Intelligence Engine
  static const String pdfAiSummarize = '/pdf/ai/summarize';
  static const String aiPdfExtract = '/ai/pdf/extract';
  static const String aiPdfSummarize = '/ai/pdf/summarize';
  static const String aiPdfHistory = '/ai/pdf/history';
  static String aiPdfHistoryItem(String id) => '/ai/pdf/history/$id';
  static const String aiPdfAsk = '/ai/pdf/ask';
  static const String aiPdfExport = '/ai/pdf/export';
  static const String aiPdfTranslateLayout = '/ai/pdf/translate-layout';
  static const String aiPdfQuestions = '/ai/pdf/questions';
  static const String aiPdfQuestionsExport = '/ai/pdf/questions/export';
  static const String pdfAiTranslate = '/pdf/ai/translate';
  static const String pdfAiMarkdown = '/pdf/ai/markdown';
  static const String pdfAiQuestions = '/pdf/ai/questions';
  static const String pdfAiHistory = '/pdf/ai/history';
  static String pdfAiJob(String jobId) => '/pdf/ai/jobs/$jobId';
  static String pdfAiHistoryItem(String id) => '/pdf/ai/history/$id';

  // Translation Service Endpoints
  static const String translationDetectLanguage =
      '/translation/detect-language';
  static const String translationTranslateText = '/translation/translate-text';
  static const String translationTranslatePdf = '/translation/translate-pdf';
  static const String translationLanguages = '/translation/languages';
  static String translationJob(String jobId) => '/translation/jobs/$jobId';

  // Phase 7 & Phase H: Account, Security, Teams, Signatures & Workflows
  static const String profile = '/profile';
  static const String profileAvatar = '/profile/avatar';
  static const String profileLoginHistory = '/profile/login-history';
  static const String changePassword = '/auth/change-password';
  static const String sessions = '/auth/sessions';
  static String session(String id) => '/auth/sessions/$id';
  static const String logoutAll = '/auth/logout-all';

  // Team Collaboration
  static const String teams = '/teams';
  static String team(String id) => '/teams/$id';
  static String teamInvitations(String teamId) => '/teams/$teamId/invitations';
  static const String pendingInvitations = '/teams/invitations/pending';
  static String respondInvitation(String id) =>
      '/teams/invitations/$id/respond';
  static String teamMember(String teamId, String userId) =>
      '/teams/$teamId/members/$userId';

  // Saved Signatures & Signature Requests (Tool 71)
  static const String signatures = '/signatures';
  static String signature(String id) => '/signatures/$id';
  static const String signatureRequests = '/signature-requests';
  static String signatureRequest(String id) => '/signature-requests/$id';
  static String addSignatureRecipients(String id) =>
      '/signature-requests/$id/recipients';
  static String cancelSignatureRequest(String id) =>
      '/signature-requests/$id/cancel';
  static String remindSignatureRequest(String id) =>
      '/signature-requests/$id/remind';
  static String signatureRequestSign(String token) =>
      '/signature-requests/sign/$token';
  static String signatureRequestOtpRequest(String token) =>
      '/signature-requests/sign/$token/otp/request';
  static String signatureRequestOtpVerify(String token) =>
      '/signature-requests/sign/$token/otp/verify';
  static String signatureRequestDecline(String token) =>
      '/signature-requests/sign/$token/decline';
  static String downloadSignatureRequestDoc(
    String id, {
    String type = 'completed',
    String? token,
  }) {
    final base = '/signature-requests/$id/download?type=$type';
    if (token != null && token.isNotEmpty) {
      return '$base&token=${Uri.encodeComponent(token)}';
    }
    return base;
  }

  // User In-App Signature & Workflow Notifications
  static const String userNotifications = '/notifications/user';
  static const String markAllUserNotificationsRead =
      '/notifications/user/mark-all-read';
  static const String supportTickets = '/notifications/support-tickets';
  static const String mySupportTickets = '/notifications/support-tickets/my';

  // Office Collabora WOPI Sessions
  static const String officeSessions = '/office/sessions';
  static String officeSession(String id) => '/office/sessions/$id';
  static String officeSessionRenew(String id) => '/office/sessions/$id/renew';
  static String officeSessionDownload(String id) =>
      '/office/sessions/$id/download';

  // Workflows Automation
  static const String workflows = '/workflows';
  static String workflow(String id) => '/workflows/$id';
  static String executeWorkflow(String id) => '/workflows/$id/execute';
  static String workflowExecutions(String id) => '/workflows/$id/executions';

  // Smart Feature Recommendation Assistant & Agent (Phase 1 & Phase 2)
  static const String assistantChat = '/assistant/chat';
  static const String assistantUsage = '/assistant/usage';
  static const String assistantFeatures = '/assistant/features';
  static const String assistantConversations = '/assistant/conversations';
  static String assistantConversation(String id) =>
      '/assistant/conversations/$id';
  static const String assistantFeedback = '/assistant/feedback';

  // Ollama Local & Edge AI Endpoints (Phase 4 & Phase 5)
  static const String ollamaStatus = '/ollama/status';
  static const String ollamaChat = '/ollama/chat';
  static const String ollamaChatStream = '/ollama/chat/stream';
  static const String ollamaToolsCatalog = '/ollama/tools/catalog';
  static const String ollamaToolsValidate = '/ollama/tools/validate';

  // Admin Panel & Management (RBAC: SUPER_ADMIN, OPERATIONS_ADMIN, FINANCE_ADMIN, SUPPORT_ADMIN)
  static const String adminAuthMe = '/admin/auth/me';
  static const String adminDashboard = '/admin/dashboard';
  static const String adminPresence = '/admin/presence';
  static const String adminUsers = '/admin/users';
  static String adminUserDetail(String id) => '/admin/users/$id';
  static String adminUserStatus(String id) => '/admin/users/$id/status';
  static String adminUserRole(String id) => '/admin/users/$id/role';
  static const String adminAdmins = '/admin/admins';
  static String adminPermissions(String id) => '/admin/admins/$id/permissions';
  static const String adminRoles = '/admin/roles';
  static const String adminSubscriptions = '/admin/subscriptions';
  static const String adminPayments = '/admin/payments';
  static String adminPaymentRefund(String id) => '/admin/payments/$id/refund';
  static const String adminAi = '/admin/ai';
  static const String adminDocumentsAnalytics = '/admin/documents/analytics';
  static const String adminStorage = '/admin/storage';
  static const String adminNotifications = '/admin/notifications';
  static String adminNotificationPublish(String id) =>
      '/admin/notifications/$id/publish';
  static const String adminSupport = '/admin/support';
  static String adminSupportDetail(String id) => '/admin/support/$id';
  static String adminSupportReply(String id) => '/admin/support/$id/reply';
  static const String adminSystemHealth = '/admin/system/health';
  static const String adminAuditLogs = '/admin/audit-logs';
  static const String adminLoginHistory = '/admin/login-history';
  static const String adminSettingsEmail = '/admin/settings/email';
  static const String adminSettingsPassword = '/admin/settings/password';
}
