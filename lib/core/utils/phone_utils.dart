import 'package:flutter/services.dart';

/// Phone normalization for login / mobile fields.
/// Accepts any 10-digit number (no 6–9 first-digit rule).
String normalizeLoginIdentifier(String raw) {
  var loginId = raw.trim();
  var phone = loginId.replaceAll(RegExp(r'\D'), '');
  if (phone.length == 12 && phone.startsWith('91')) {
    phone = phone.substring(2);
  }
  if (phone.length == 11 && phone.startsWith('0')) {
    phone = phone.substring(1);
  }
  if (phone.length == 11 && RegExp(r'^\d{10}').hasMatch(phone)) {
    phone = phone.substring(0, 10);
  }
  if (RegExp(r'^\d{10}$').hasMatch(phone)) {
    loginId = phone;
  }
  return loginId;
}

bool isValidIndianMobile(String phone) =>
    RegExp(r'^\d{10}$').hasMatch(phone.replaceAll(RegExp(r'\D'), ''));

/// True when the value looks like a phone (digits / phone punctuation only).
bool looksLikePhoneInput(String raw) {
  final t = raw.trim();
  if (t.isEmpty) return false;
  if (t.contains('@') || RegExp(r'[A-Za-z]').hasMatch(t)) return false;
  return RegExp(r'^[\d\s+\-()]+$').hasMatch(t);
}

/// Digits-only, max 10 — for dedicated mobile fields.
List<TextInputFormatter> get indianMobileInputFormatters => [
      FilteringTextInputFormatter.digitsOnly,
      LengthLimitingTextInputFormatter(10),
    ];

/// Allows email freely; when typing a phone, keeps digits only and caps at 10.
class EmailOrMobileInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = newValue.text;
    if (text.contains('@') || RegExp(r'[A-Za-z]').hasMatch(text)) {
      return newValue;
    }
    final digits = text.replaceAll(RegExp(r'\D'), '');
    final clipped = digits.length > 10 ? digits.substring(0, 10) : digits;
    return TextEditingValue(
      text: clipped,
      selection: TextSelection.collapsed(offset: clipped.length),
    );
  }
}
