import '../config/api_config.dart';

class ApiEndpoints {
  // Configurable base URL with centralized ApiConfig
  static String getDefaultBaseUrl() => ApiConfig.baseUrl;

  // Authentication endpoints implemented in backend
  static const String register = '/auth/register';
  static const String login = '/auth/login';
  static const String refresh = '/auth/refresh';
  static const String logout = '/auth/logout';
  static const String me = '/auth/me';
  static const String forgotPassword = '/auth/forgot-password';
  static const String resetPassword = '/auth/reset-password';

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

  // Document Management
  static const String documents = '/documents';
  static const String uploadDocument = '/documents/upload';
  static const String mergeDocuments = '/documents/merge';
  static String documentDetail(String id) => '/documents/$id';
  static String downloadDocument(String id) => '/documents/$id/download';
}
