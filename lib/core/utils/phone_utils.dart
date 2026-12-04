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

/// Strip non-digits / clip length while keeping the caret on the same digit.
/// Fixes mid-number edits jumping the cursor to the end.
TextEditingValue digitsOnlyClippedEditingValue(
  TextEditingValue value, {
  int maxLength = 10,
}) {
  final text = value.text;
  final selEnd = value.selection.isValid
      ? value.selection.extentOffset.clamp(0, text.length)
      : text.length;
  final digitsBeforeCursor =
      text.substring(0, selEnd).replaceAll(RegExp(r'\D'), '');
  var digits = text.replaceAll(RegExp(r'\D'), '');
  if (digits.length > maxLength) {
    digits = digits.substring(0, maxLength);
  }
  final offset = digitsBeforeCursor.length.clamp(0, digits.length);
  return TextEditingValue(
    text: digits,
    selection: TextSelection.collapsed(offset: offset),
    composing: TextRange.empty,
  );
}

/// Digits-only, max 10 — for dedicated mobile fields (cursor-safe).
List<TextInputFormatter> get indianMobileInputFormatters => [
      _DigitsOnlyMaxLengthFormatter(10),
    ];

/// Digits-only OTP / short codes (cursor-safe).
List<TextInputFormatter> otpDigitInputFormatters({int maxLength = 6}) => [
      _DigitsOnlyMaxLengthFormatter(maxLength),
    ];

class _DigitsOnlyMaxLengthFormatter extends TextInputFormatter {
  _DigitsOnlyMaxLengthFormatter(this.maxLength);

  final int maxLength;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    return digitsOnlyClippedEditingValue(newValue, maxLength: maxLength);
  }
}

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
    return digitsOnlyClippedEditingValue(newValue, maxLength: 10);
  }
}
