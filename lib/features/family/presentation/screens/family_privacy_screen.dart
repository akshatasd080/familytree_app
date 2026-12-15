import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../app/theme.dart';
import '../../../../core/mixins/family_id_reload_mixin.dart';
import '../../../../core/utils/phone_utils.dart';
import '../../../../core/widgets/ft_branded_page.dart';
import '../../../../core/widgets/responsive.dart';
import '../../data/family_api_service.dart';
import '../../domain/ego_tree.dart' show normalizeTreeCardShow;
import '../../domain/profile_privacy.dart';

/// Privacy controls (same fields as web Profile privacy toggles).
class FamilyPrivacyScreen extends StatefulWidget {
  const FamilyPrivacyScreen({super.key});

  @override
  State<FamilyPrivacyScreen> createState() => _FamilyPrivacyScreenState();
}

class _FamilyPrivacyScreenState extends State<FamilyPrivacyScreen>
    with FamilyIdReloadMixin {
  Map<String, String> _privacy = normalizePrivacy(const {});
  Map<String, dynamic> _profile = const {};
  bool _loading = true;
  bool _saving = false;
  String? _error;

  static const _fields = [
    ('phone', 'Phone number', 'Who can see your mobile on the tree and profile'),
    (
      'dateOfBirth',
      'Date of birth',
      'Who can see your birthday and age details'
    ),
    ('bloodGroup', 'Blood group', 'Who can see your blood group'),
    ('education', 'Education', 'Who can see your education history'),
    ('job', 'Job', 'Who can see your job titles, occupation and workplaces'),
    ('facebook', 'Facebook', 'Who can see your Facebook profile link'),
    ('instagram', 'Instagram', 'Who can see your Instagram profile link'),
    ('linkedin', 'LinkedIn', 'Who can see your LinkedIn profile link'),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      startWatchingFamilyId(_load);
      _load();
    });
  }

  @override
  void dispose() {
    stopWatchingFamilyId();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res =
          await context.read<FamilyApiService>().getMyFamilyProfile();
      final data = res.data is Map
          ? Map<String, dynamic>.from(res.data as Map)
          : <String, dynamic>{};
      final profile = data['profile'] is Map
          ? Map<String, dynamic>.from(data['profile'] as Map)
          : data;
      setState(() {
        _profile = profile;
        _privacy = normalizePrivacy(profile['privacy'] ?? data['privacy']);
      });
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final name = (_profile['name'] ?? '').toString().trim();
      final phone = (_profile['phone'] ??
              _profile['contactNumber'] ??
              '')
          .toString()
          .replaceAll(RegExp(r'\D'), '');
      if (!isValidIndianMobile(phone)) {
        setState(() {
          _saving = false;
          _error = 'Complete your profile phone before saving privacy';
        });
        return;
      }
      final educations =
          _profile['educations'] is List ? _profile['educations'] as List : [];
      final jobs = _profile['jobs'] is List ? _profile['jobs'] as List : [];
      final email = (_profile['email'] ?? '')
          .toString()
          .trim()
          .toLowerCase();
      final emailOk = email.isNotEmpty &&
          !email.endsWith('@phone.familytree.local');
      await context.read<FamilyApiService>().updateMyFamilyProfile({
        if (name.isNotEmpty) 'name': name,
        'phone': phone,
        // Omit email when empty so backend does not require it (phone-only users).
        if (emailOk) 'email': email,
        'location': (_profile['location'] ?? '').toString(),
        'dateOfBirth': _profile['dateOfBirth'],
        'dateOfMarriage': _profile['dateOfMarriage'],
        'bloodGroup': _profile['bloodGroup'] ?? '',
        'about': _profile['about'] ?? '',
        'treeCardShow': normalizeTreeCardShow(_profile['treeCardShow']),
        // The server replaces these on every save, so send the saved values back.
        'occupationLabel': (_profile['occupationLabel'] ?? '').toString(),
        'facebook': (_profile['facebook'] ?? '').toString(),
        'instagram': (_profile['instagram'] ?? '').toString(),
        'linkedin': (_profile['linkedin'] ?? '').toString(),
        'educations': educations,
        'jobs': jobs,
        'privacy': _privacy,
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Privacy preferences saved')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FtBrandedPage(
      title: 'Privacy',
      subtitle: 'Control what your family can see',
      body: ResponsiveBody(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                children: [
                  FtSoftCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Privacy Preferences',
                          style: AppTheme.display(
                            size: 22,
                            color: AppTheme.forestDark,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'These match the privacy toggles on your Profile. Public fields are visible to family members; private fields stay hidden except from you and family admins.',
                          style: AppTheme.body(
                            color: AppTheme.muted,
                            size: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (_error != null) ...[
                    Text(
                      _error!,
                      style: AppTheme.body(color: Colors.red, size: 13),
                    ),
                    const SizedBox(height: 10),
                  ],
                  for (final field in _fields) ...[
                    _PrivacyToggleCard(
                      title: field.$2,
                      subtitle: field.$3,
                      value: _privacy[field.$1] ?? 'private',
                      onChanged: (v) => setState(
                        () => _privacy = {..._privacy, field.$1: v},
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  const SizedBox(height: 8),
                  FilledButton(
                    onPressed: _saving ? null : _save,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppTheme.forest,
                      foregroundColor: Colors.black,
                      minimumSize: const Size.fromHeight(48),
                    ),
                    child: _saving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Save privacy'),
                  ),
                ],
              ),
      ),
    );
  }
}

class _PrivacyToggleCard extends StatelessWidget {
  const _PrivacyToggleCard({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final isPublic = value == 'public';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.borderSoft),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: AppTheme.body(weight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: AppTheme.body(size: 12, color: AppTheme.muted),
          ),
          const SizedBox(height: 10),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'public', label: Text('Public')),
              ButtonSegment(value: 'private', label: Text('Private')),
            ],
            selected: {isPublic ? 'public' : 'private'},
            onSelectionChanged: (s) => onChanged(s.first),
          ),
        ],
      ),
    );
  }
}
