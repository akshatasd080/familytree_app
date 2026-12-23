import 'package:flutter/material.dart';

import '../../../../app/theme.dart';

/// Shown instead of an error when the account has no family yet.
class NoFamilyView extends StatelessWidget {
  const NoFamilyView({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          'No family',
          textAlign: TextAlign.center,
          style: AppTheme.body(
            size: 15,
            weight: FontWeight.w700,
            color: AppTheme.muted,
          ),
        ),
      ),
    );
  }
}
