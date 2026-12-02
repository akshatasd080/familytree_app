import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../features/family/presentation/providers/family_providers.dart';

/// Reloads screen data when the selected family changes.
mixin FamilyIdReloadMixin<T extends StatefulWidget> on State<T> {
  String? _watchedFamilyId;
  FamilySessionProvider? _session;
  VoidCallback? _familyListener;
  VoidCallback? _onFamilyChanged;

  void startWatchingFamilyId(VoidCallback onFamilyChanged) {
    stopWatchingFamilyId();
    _onFamilyChanged = onFamilyChanged;
    final session = context.read<FamilySessionProvider>();
    _session = session;
    _watchedFamilyId = session.familyId;
    _familyListener = () {
      final next = _session?.familyId;
      if (next == _watchedFamilyId) return;
      _watchedFamilyId = next;
      _onFamilyChanged?.call();
    };
    session.addListener(_familyListener!);
  }

  void stopWatchingFamilyId() {
    if (_session != null && _familyListener != null) {
      _session!.removeListener(_familyListener!);
    }
    _session = null;
    _familyListener = null;
    _onFamilyChanged = null;
  }
}
