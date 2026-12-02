import 'package:flutter/material.dart';

/// Bottom inset that clears the system navigation / gesture bar.
/// Prefer [viewPadding] so it still applies under edge-to-edge layouts.
double safeBottomInset(BuildContext context, {double extra = 0}) {
  return MediaQuery.viewPaddingOf(context).bottom + extra;
}
