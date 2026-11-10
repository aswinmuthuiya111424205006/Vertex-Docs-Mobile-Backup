class ApiException implements Exception {
  final int statusCode;
  final String errorType;
  final String message;
  final List<dynamic>? errors;
  final Map<String, dynamic>? rawBody;

  ApiException({
    required this.statusCode,
    required this.errorType,
    required this.message,
    this.errors,
    this.rawBody,
  });

  @override
  String toString() => message;
}

class NetworkException implements Exception {
  final String message;
  NetworkException([
    this.message =
        'Network connection failed. Please check your internet or server IP.',
  ]);

  @override
  String toString() => message;
}

class UnauthorizedException extends ApiException {
  UnauthorizedException([
    String message = 'Session expired or invalid credentials.',
  ]) : super(statusCode: 401, errorType: 'Unauthorized', message: message);
}
