class ApiException implements Exception {
  ApiException({
    required this.message,
    this.statusCode,
    this.code,
    this.data,
  });

  final String message;
  final int? statusCode;
  final String? code;
  final dynamic data;

  bool get isFamilyInactive => code == 'FAMILY_INACTIVE';

  bool get isMemberInactive => code == 'MEMBER_INACTIVE';

  bool get isInactiveBlock => isFamilyInactive || isMemberInactive;

  /// Safe text for UI — never shows Dio/stack jargon.
  String get userMessage => sanitize(message, statusCode: statusCode);

  static String sanitize(Object? error, {int? statusCode}) {
    final raw = error?.toString().trim() ?? '';
    if (raw.isNotEmpty && !isTechnicalMessage(raw)) {
      return raw;
    }
    return messageForStatus(statusCode) ??
        'Something went wrong. Please try again.';
  }

  static bool isTechnicalMessage(String message) {
    final m = message.toLowerCase();
    return m.contains('validatestatus') ||
        m.contains('requestoptions') ||
        m.contains('dioexception') ||
        m.contains('dio error') ||
        m.contains('status code of') ||
        m.contains('apparently valid request') ||
        m.contains('developer.mozilla.org') ||
        m.contains('xmlhttprequest') ||
        m.contains('socketexception') ||
        m.contains('http exception') ||
        m.contains('handshakeexception') ||
        (m.contains('exception was thrown') && m.contains('status code'));
  }

  static String? messageForStatus(int? status) {
    if (status == null) return null;
    if (status == 401) {
      return 'Invalid email/mobile or password.';
    }
    if (status == 403) {
      return 'You do not have permission to do that.';
    }
    if (status == 404) {
      return 'Service not found. Please try again later.';
    }
    if (status == 408 || status == 504) {
      return 'The server took too long to respond. Please try again.';
    }
    if (status == 429) {
      return 'Too many attempts. Please wait a moment and try again.';
    }
    if (status == 502 || status == 503) {
      return 'Server is temporarily unavailable. Please try again in a moment.';
    }
    if (status >= 500) {
      return 'Server is temporarily unavailable. Please try again in a moment.';
    }
    if (status >= 400) {
      return 'Request failed. Please check your details and try again.';
    }
    return null;
  }

  @override
  String toString() => userMessage;
}
