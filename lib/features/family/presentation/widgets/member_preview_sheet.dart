import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../../../app/router.dart';
import '../../../../app/theme.dart';
import '../../../../core/utils/media_url.dart';
import '../../../../core/utils/phone_utils.dart';
import '../../../../core/utils/safe_bottom.dart';
import '../../../../core/utils/validators.dart';
import '../../../auth/presentation/providers/auth_providers.dart';
import '../../data/family_api_service.dart';
import '../../data/models/family_models.dart';
import '../../domain/ego_tree.dart';
import '../../domain/member_status_copy.dart';
import '../../domain/profile_privacy.dart';
import '../../domain/social_links.dart';
import '../providers/family_providers.dart';
import 'avatar_preview_dialog.dart';
import 'phone_change_otp_dialog.dart';
import 'state_city_select.dart';

const _editBloodGroups = [
  'A+',
  'A-',
  'B+',
  'B-',
  'AB+',
  'AB-',
  'O+',
  'O-',
  'Unknown',
];

const _relationshipChoices = <String>[
  'Father',
  'Mother',
  'Son',
  'Daughter',
  'Brother',
  'Sister',
  'Husband',
  'Wife',
  'Spouse',
  'Grandfather',
  'Grandmother',
  'Uncle',
  'Aunt',
  'Nephew',
  'Niece',
  'Cousin',
  'Relative',
];

Future<void> showMemberPreviewSheet({
  required BuildContext context,
  required FamilyMember member,
  required String familyId,
  required Future<void> Function() onChanged,
  bool isAdmin = false,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _MemberPreviewSheet(
      member: member,
      familyId: familyId,
      onChanged: onChanged,
      isAdmin: isAdmin,
    ),
  );
}

class _MemberPreviewSheet extends StatelessWidget {
  const _MemberPreviewSheet({
    required this.member,
    required this.familyId,
    required this.onChanged,
    this.isAdmin = false,
  });

  final FamilyMember member;
  final String familyId;
  final Future<void> Function() onChanged;
  final bool isAdmin;

  String _joinedLabel() {
    final raw = member.joinedAt;
    if (raw == null || raw.isEmpty) return '—';
    final dt = DateTime.tryParse(raw);
    if (dt == null) return raw;
    return DateFormat('MMM d, y · h:mm a').format(dt.toLocal());
  }

  @override
  Widget build(BuildContext context) {
    final url = mediaUrl(member.avatar);
    final meId = context.watch<AuthProvider>().user?.id;
    final isSelf = meId != null &&
        meId.isNotEmpty &&
        (member.userId == meId || member.id == meId);
    final privacy = privacyOfMember(profileInfo: member.profileInfo);
    final canSeePrivate = canSeePrivateFields(
      isAdmin: isAdmin,
      isSelf: isSelf,
    );
    final phonePrivate = isFieldPrivate(
      privacy,
      'phone',
      canSeePrivate: canSeePrivate,
    );
    final phone = (member.phone ?? member.profileInfo['phone'] ?? '')
        .toString()
        .trim();
    final email = member.displayEmail;
    final location = (member.location ?? '').trim();
    final phoneLabel = phone.isNotEmpty
        ? phone
        : privateOrEmptyLabel(isPrivate: phonePrivate, emptyLabel: '—');

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Align(
        alignment: Alignment.bottomCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 520,
            maxHeight: MediaQuery.sizeOf(context).height * 0.88,
          ),
          child: Material(
            color: AppTheme.card,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
            clipBehavior: Clip.antiAlias,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 10),
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppTheme.border,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 14, 8, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Member Preview',
                          style: AppTheme.display(size: 20),
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
                    child: Column(
                      children: [
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [AppTheme.unreadFill, AppTheme.softFill],
                            ),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: AppTheme.borderSoft),
                          ),
                          child: Row(
                            children: [
                              AvatarPreviewTap(
                                src: url,
                                name: member.name,
                                child: CircleAvatar(
                                  radius: 32,
                                  backgroundColor:
                                      AppTheme.forest.withValues(alpha: 0.12),
                                  backgroundImage:
                                      url != null ? NetworkImage(url) : null,
                                  child: url == null
                                      ? Text(
                                          member.name.isNotEmpty
                                              ? member.name[0].toUpperCase()
                                              : '?',
                                          style: AppTheme.display(
                                            size: 22,
                                            color: AppTheme.forest,
                                          ),
                                        )
                                      : null,
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      member.name,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppTheme.display(
                                        size: 20,
                                        color: member.isAlive
                                            ? AppTheme.ink
                                            : const Color(0xFFB91C1C),
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      member.relationship ?? 'Family',
                                      style: AppTheme.body(
                                        size: 13,
                                        color: AppTheme.muted,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 6,
                                      children: [
                                        _Chip(
                                          label: (member.status ?? 'ACTIVE')
                                              .toUpperCase(),
                                          color: member.isMembershipActive
                                              ? const Color(0xFF059669)
                                              : const Color(0xFFB45309),
                                          bg: member.isMembershipActive
                                              ? const Color(0xFFD1FAE5)
                                              : const Color(0xFFFEF3C7),
                                        ),
                                        _Chip(
                                          label: member.isAlive
                                              ? 'Alive'
                                              : 'Memorial',
                                          color: member.isAlive
                                              ? const Color(0xFF0369A1)
                                              : const Color(0xFFBE123C),
                                          bg: member.isAlive
                                              ? const Color(0xFFE0F2FE)
                                              : const Color(0xFFFFE4E6),
                                        ),
                                        if (member.isOwner)
                                          const _Chip(
                                            label: 'Owner',
                                            color: Color(0xFF7C3AED),
                                            bg: Color(0xFFEDE9FE),
                                          )
                                        else if (member.isAdmin)
                                          const _Chip(
                                            label: 'Admin',
                                            color: Color(0xFF0369A1),
                                            bg: Color(0xFFE0F2FE),
                                          ),
                                        if (member.invitePending)
                                          const _Chip(
                                            label: 'Pending',
                                            color: Color(0xFFC2410C),
                                            bg: Color(0xFFFFEDD5),
                                          ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                        _InfoTile(
                          icon: Icons.place_outlined,
                          label: 'Location',
                          value: location.isEmpty ? '—' : location,
                        ),
                        _InfoTile(
                          icon: Icons.phone_outlined,
                          label: 'Phone',
                          value: phoneLabel,
                        ),
                        if (email.isNotEmpty) ...[
                          _InfoTile(
                            icon: Icons.mail_outline,
                            label: 'Email',
                            value: email,
                          ),
                          _InfoTile(
                            icon: Icons.verified_outlined,
                            label: 'Email status',
                            value: member.emailStatus?.isNotEmpty == true
                                ? member.emailStatus!
                                : 'Unverified',
                          ),
                        ],
                        _InfoTile(
                          icon: Icons.badge_outlined,
                          label: 'Status',
                          value: member.status ?? '—',
                        ),
                        _InfoTile(
                          icon: Icons.favorite_outline,
                          label: 'Alive',
                          value: member.isAlive ? 'Yes' : 'Memorial',
                        ),
                        _InfoTile(
                          icon: Icons.event_available_outlined,
                          label: 'Joined',
                          value: _joinedLabel(),
                          last: true,
                        ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    16,
                    8,
                    16,
                    16 + safeBottomInset(context),
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () => Navigator.pop(context),
                              child: const Text('Close'),
                            ),
                          ),
                          if (isAdmin || isSelf) ...[
                            const SizedBox(width: 10),
                            Expanded(
                              child: FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  backgroundColor: const Color(0xFF0284C7),
                                ),
                                onPressed: () async {
                                  Navigator.pop(context);
                                  final updated = await showMemberEditSheet(
                                    context: context,
                                    member: member,
                                    familyId: familyId,
                                  );
                                  if (updated != null) await onChanged();
                                },
                                icon: const Icon(Icons.edit_outlined, size: 18),
                                label: const Text('Edit'),
                              ),
                            ),
                          ],
                        ],
                      ),
                      if (isAdmin && !member.isOwner) ...[
                        const SizedBox(height: 8),
                        if (member.hasLoginAccount && member.isAlive)
                          SizedBox(
                            width: double.infinity,
                            child: OutlinedButton.icon(
                              onPressed: () async {
                                final nextAdmin = !member.isAdmin;
                                final ok = await showDialog<bool>(
                                  context: context,
                                  builder: (ctx) => AlertDialog(
                                    title: Text(
                                      nextAdmin
                                          ? 'Make ${member.name} an admin?'
                                          : 'Remove admin from ${member.name}?',
                                    ),
                                    content: Text(
                                      nextAdmin
                                          ? 'They can manage members, join requests, and family settings.'
                                          : 'They will become a regular family member.',
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.pop(ctx, false),
                                        child: const Text('Cancel'),
                                      ),
                                      FilledButton(
                                        onPressed: () =>
                                            Navigator.pop(ctx, true),
                                        child: Text(
                                          nextAdmin
                                              ? 'Make admin'
                                              : 'Remove admin',
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                                if (ok != true || !context.mounted) return;
                                try {
                                  await context
                                      .read<FamilyApiService>()
                                      .setFamilyMemberAdmin(
                                        familyId,
                                        member.id,
                                        nextAdmin,
                                      );
                                  if (!context.mounted) return;
                                  Navigator.pop(context);
                                  await onChanged();
                                } catch (e) {
                                  if (!context.mounted) return;
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text('$e')),
                                  );
                                }
                              },
                              icon: Icon(
                                member.isAdmin
                                    ? Icons.shield_outlined
                                    : Icons.admin_panel_settings_outlined,
                                size: 18,
                              ),
                              label: Text(
                                member.isAdmin ? 'Remove admin' : 'Make admin',
                              ),
                            ),
                          ),
                        if (member.hasLoginAccount && member.isAlive)
                          const SizedBox(height: 8),
                        Row(
                          children: [
                            if (member.isAlive)
                              Expanded(
                                child: OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: const Color(0xFFBE123C),
                                  ),
                                  onPressed: () async {
                                    final ok = await showDialog<bool>(
                                      context: context,
                                      builder: (ctx) => AlertDialog(
                                        title: Text(
                                          'Mark ${member.name} as not alive?',
                                        ),
                                        content: const Text(
                                          'They stay on the family tree as a memorial. They will no longer appear in chats or rooms.',
                                        ),
                                        actions: [
                                          TextButton(
                                            onPressed: () =>
                                                Navigator.pop(ctx, false),
                                            child: const Text('Cancel'),
                                          ),
                                          FilledButton(
                                            style: FilledButton.styleFrom(
                                              backgroundColor:
                                                  const Color(0xFFBE123C),
                                            ),
                                            onPressed: () =>
                                                Navigator.pop(ctx, true),
                                            child: const Text('Mark memorial'),
                                          ),
                                        ],
                                      ),
                                    );
                                    if (ok != true || !context.mounted) return;
                                    try {
                                      await context
                                          .read<FamilyApiService>()
                                          .updateFamilyMember(
                                        familyId,
                                        member.id,
                                        {
                                          'isAlive': false,
                                          'profileInfo': {
                                            ...member.profileInfo,
                                            'isAlive': false,
                                          },
                                        },
                                      );
                                      if (!context.mounted) return;
                                      Navigator.pop(context);
                                      await onChanged();
                                    } catch (e) {
                                      if (!context.mounted) return;
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                        SnackBar(content: Text('$e')),
                                      );
                                    }
                                  },
                                  icon: const Icon(
                                    Icons.favorite_border,
                                    size: 18,
                                  ),
                                  label: const Text('Memorial'),
                                ),
                              ),
                            if (member.isAlive) const SizedBox(width: 10),
                            Expanded(
                              child: OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: member.isMembershipActive
                                      ? const Color(0xFFB45309)
                                      : const Color(0xFF059669),
                                ),
                                onPressed: () async {
                                  final nextActive = !member.isMembershipActive;
                                  final ok = await showDialog<bool>(
                                    context: context,
                                    builder: (ctx) => AlertDialog(
                                      title: Text(
                                        nextActive
                                            ? MemberStatusCopy.activateTitle(
                                                member.name,
                                              )
                                            : MemberStatusCopy.deactivateTitle(
                                                member.name,
                                              ),
                                      ),
                                      content: Text(
                                        nextActive
                                            ? MemberStatusCopy.activateBody
                                            : MemberStatusCopy.deactivateBody,
                                      ),
                                      actions: [
                                        TextButton(
                                          onPressed: () =>
                                              Navigator.pop(ctx, false),
                                          child: const Text('Cancel'),
                                        ),
                                        FilledButton(
                                          style: FilledButton.styleFrom(
                                            backgroundColor: nextActive
                                                ? const Color(0xFF059669)
                                                : const Color(0xFFBE123C),
                                          ),
                                          onPressed: () =>
                                              Navigator.pop(ctx, true),
                                          child: Text(
                                            nextActive ? 'Activate' : 'Deactivate',
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                  if (ok != true || !context.mounted) return;
                                  try {
                                    final res = await context
                                        .read<FamilyApiService>()
                                        .setFamilyMemberStatus(
                                          familyId,
                                          member.id,
                                          nextActive,
                                        );
                                    if (!context.mounted) return;
                                    final message =
                                        MemberStatusCopy.successMessage(
                                      res.data,
                                      nextActive: nextActive,
                                      name: member.name,
                                    );
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(message),
                                        action: nextActive
                                            ? SnackBarAction(
                                                label: 'Link relationships',
                                                onPressed: () => context
                                                    .openShell(
                                                  '/family/relationship',
                                                ),
                                              )
                                            : null,
                                      ),
                                    );
                                    try {
                                      final session = context
                                          .read<FamilySessionProvider>();
                                      await context
                                          .read<FamilyChatUnreadProvider>()
                                          .refresh(families: session.families);
                                    } catch (_) {}
                                    if (!context.mounted) return;
                                    Navigator.pop(context);
                                    await onChanged();
                                  } catch (e) {
                                    if (!context.mounted) return;
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(content: Text('$e')),
                                    );
                                  }
                                },
                                icon: Icon(
                                  member.isMembershipActive
                                      ? Icons.person_off_outlined
                                      : Icons.person_add_alt_1_outlined,
                                  size: 18,
                                ),
                                label: Text(
                                  member.isMembershipActive
                                      ? 'Deactivate'
                                      : 'Activate',
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (!isSelf) ...[
                          const SizedBox(height: 8),
                          SizedBox(
                            width: double.infinity,
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: const Color(0xFFBE123C),
                                side: const BorderSide(
                                  color: Color(0xFFFDA4AF),
                                ),
                              ),
                              onPressed: () async {
                                final ok = await showDialog<bool>(
                                  context: context,
                                  builder: (ctx) => AlertDialog(
                                    title: Text(
                                      MemberStatusCopy.deleteTitle(member.name),
                                    ),
                                    content: const Text(
                                      MemberStatusCopy.deleteBody,
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.pop(ctx, false),
                                        child: const Text('Cancel'),
                                      ),
                                      FilledButton(
                                        style: FilledButton.styleFrom(
                                          backgroundColor:
                                              const Color(0xFFBE123C),
                                        ),
                                        onPressed: () =>
                                            Navigator.pop(ctx, true),
                                        child: const Text('Delete from family'),
                                      ),
                                    ],
                                  ),
                                );
                                if (ok != true || !context.mounted) return;
                                try {
                                  final res = await context
                                      .read<FamilyApiService>()
                                      .removeFamilyMember(familyId, member.id);
                                  if (!context.mounted) return;
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        MemberStatusCopy.deleteSuccessMessage(
                                          res.data,
                                          name: member.name,
                                        ),
                                      ),
                                    ),
                                  );
                                  try {
                                    final session = context
                                        .read<FamilySessionProvider>();
                                    await context
                                        .read<FamilyChatUnreadProvider>()
                                        .refresh(families: session.families);
                                  } catch (_) {}
                                  if (!context.mounted) return;
                                  Navigator.pop(context);
                                  await onChanged();
                                } catch (e) {
                                  if (!context.mounted) return;
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text('$e')),
                                  );
                                }
                              },
                              icon: const Icon(Icons.delete_outline, size: 18),
                              label: const Text('Delete from family'),
                            ),
                          ),
                        ],
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({
    required this.label,
    required this.color,
    required this.bg,
  });

  final String label;
  final Color color;
  final Color bg;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w800,
          color: color,
          letterSpacing: 0.2,
        ),
      ),
    );
  }
}

class _InfoTile extends StatelessWidget {
  const _InfoTile({
    required this.icon,
    required this.label,
    required this.value,
    this.last = false,
  });

  final IconData icon;
  final String label;
  final String value;
  final bool last;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: EdgeInsets.only(bottom: last ? 0 : 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      decoration: BoxDecoration(
        color: AppTheme.softFill,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.borderSoft),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: AppTheme.forest),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: AppTheme.body(size: 11, color: AppTheme.muted),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: AppTheme.body(
                    size: 13,
                    weight: FontWeight.w600,
                    color: AppTheme.ink,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Opens the web-parity member edit sheet (includes Education + Job).
/// Returns the updated [FamilyMember] on save, or null if cancelled.
Future<FamilyMember?> showMemberEditSheet({
  required BuildContext context,
  required FamilyMember member,
  required String familyId,
}) async {
  return showModalBottomSheet<FamilyMember>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppTheme.canvas,
    showDragHandle: true,
    builder: (ctx) => _MemberEditSheet(member: member, familyId: familyId),
  );
}

class _MemberEditSheet extends StatefulWidget {
  const _MemberEditSheet({
    required this.member,
    required this.familyId,
  });

  final FamilyMember member;
  final String familyId;

  @override
  State<_MemberEditSheet> createState() => _MemberEditSheetState();
}

class _EditPairFields {
  _EditPairFields(String a, String b)
      : a = TextEditingController(text: a),
        b = TextEditingController(text: b);

  final TextEditingController a;
  final TextEditingController b;

  void dispose() {
    a.dispose();
    b.dispose();
  }
}

class _MemberEditSheetState extends State<_MemberEditSheet> {
  late final TextEditingController _name;
  late final TextEditingController _email;
  late final TextEditingController _phone;
  late final TextEditingController _notes;
  late final TextEditingController _occupationLabel;
  late String _location;
  late String _relationship;
  late String _savedPhone;
  late String _savedEmail;
  late String _gender;
  late String _blood;
  late String _treeCardShow;
  String? _dob;
  String? _avatar;
  bool _saving = false;
  bool _uploadingPhoto = false;
  String? _error;
  final List<_EditPairFields> _educations = [];
  final List<_EditPairFields> _jobs = [];

  @override
  void initState() {
    super.initState();
    final m = widget.member;
    final info = m.profileInfo;
    _name = TextEditingController(text: m.name);
    _email = TextEditingController(text: m.displayEmail);
    _savedEmail = m.displayEmail;
    final phone = (m.phone ?? info['phone'] ?? '')
        .toString()
        .replaceAll(RegExp(r'\D'), '');
    final digits = phone.length > 10 ? phone.substring(phone.length - 10) : phone;
    _phone = TextEditingController(text: digits);
    _savedPhone = digits;
    _location = (m.location ?? info['location'] ?? '').toString();
    _notes = TextEditingController(text: (info['notes'] ?? '').toString());
    _occupationLabel = TextEditingController(
      text: (info['occupationLabel'] ?? info['occupation_label'] ?? '')
          .toString(),
    );
    _gender = (m.gender ?? info['gender'] ?? '').toString().toLowerCase();
    if (_gender != 'male' && _gender != 'female') _gender = '';
    final bg = (info['bloodGroup'] ?? info['blood_group'] ?? 'Unknown')
        .toString();
    _blood = _editBloodGroups.contains(bg) ? bg : 'Unknown';
    _treeCardShow = normalizeTreeCardShow(
      info['treeCardShow'] ?? info['tree_card_show'],
    );
    final dobRaw = (info['dateOfBirth'] ?? info['date_of_birth'] ?? '')
        .toString();
    _dob = dobRaw.length >= 10 ? dobRaw.substring(0, 10) : null;
    if (_dob != null && _dob!.isEmpty) _dob = null;
    _avatar = m.avatar ?? info['avatar']?.toString();
    final rel = (m.relationship ?? '').trim();
    if (m.isSiteCreator) {
      _relationship = 'SiteCreator';
    } else if (_relationshipChoices.any((r) => r.toLowerCase() == rel.toLowerCase())) {
      _relationship = _relationshipChoices
          .firstWhere((r) => r.toLowerCase() == rel.toLowerCase());
    } else {
      _relationship = rel.isEmpty ? 'Relative' : rel;
    }

    final eduRaw = info['educations'];
    if (eduRaw is List) {
      for (final item in eduRaw.whereType<Map>()) {
        final course = (item['course'] ?? '').toString();
        final school = (item['school'] ?? '').toString();
        if (course.isNotEmpty || school.isNotEmpty) {
          _educations.add(_EditPairFields(course, school));
        }
      }
    }
    if (_educations.isEmpty) {
      final legacyEdu = (info['education'] ?? '').toString().trim();
      if (legacyEdu.isNotEmpty) {
        _educations.add(_EditPairFields(legacyEdu, ''));
      }
    }
    // Web parity: always show at least one editable education row.
    if (_educations.isEmpty) {
      _educations.add(_EditPairFields('', ''));
    }

    final jobsRaw = info['jobs'];
    if (jobsRaw is List) {
      for (final item in jobsRaw.whereType<Map>()) {
        final title = (item['title'] ?? '').toString();
        final place = (item['place'] ?? '').toString();
        if (title.isNotEmpty || place.isNotEmpty) {
          _jobs.add(_EditPairFields(title, place));
        }
      }
    }
    if (_jobs.isEmpty) {
      final occupation = (info['occupation'] ?? '').toString().trim();
      final workplace = (info['workplace'] ?? '').toString().trim();
      if (occupation.isNotEmpty || workplace.isNotEmpty) {
        _jobs.add(_EditPairFields(occupation, workplace));
      }
    }
    // Web parity: always show at least one editable job row.
    if (_jobs.isEmpty) {
      _jobs.add(_EditPairFields('', ''));
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _phone.dispose();
    _notes.dispose();
    _occupationLabel.dispose();
    for (final e in _educations) {
      e.dispose();
    }
    for (final j in _jobs) {
      j.dispose();
    }
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    final file = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      imageQuality: 85,
    );
    if (file == null) return;
    setState(() => _uploadingPhoto = true);
    try {
      final res = await context
          .read<FamilyApiService>()
          .uploadFamilyMemberPhoto(widget.familyId, file.path);
      final data = res.data;
      String? path;
      if (data is Map) {
        path = (data['avatar'] ??
                data['path'] ??
                data['filePath'] ??
                data['url'])
            ?.toString();
        final member = data['member'];
        if (member is Map) {
          path ??= (member['avatar'] ?? member['photo'])?.toString();
        }
      }
      if (path != null && path.isNotEmpty) {
        setState(() => _avatar = path);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _uploadingPhoto = false);
    }
  }

  Future<FamilyMember> _persist(String phone) async {
    final educations = [
      for (final e in _educations)
        if (e.a.text.trim().isNotEmpty || e.b.text.trim().isNotEmpty)
          {'course': e.a.text.trim(), 'school': e.b.text.trim()},
    ];
    final jobs = [
      for (final j in _jobs)
        if (j.a.text.trim().isNotEmpty || j.b.text.trim().isNotEmpty)
          {'title': j.a.text.trim(), 'place': j.b.text.trim()},
    ];
    final email = _email.text.trim().toLowerCase();
    final payload = <String, dynamic>{
      'name': _name.text.trim(),
      'location': _location.trim(),
      'notes': _notes.text.trim(),
      'gender': _gender,
      'bloodGroup': _blood,
      'treeCardShow': _treeCardShow,
      'occupationLabel': _occupationLabel.text.trim(),
      'educations': educations,
      'jobs': jobs,
      if (_dob != null) 'dateOfBirth': _dob,
      if (_avatar != null && _avatar!.isNotEmpty) 'avatar': _avatar,
    };
    if (phone.isNotEmpty) payload['phone'] = phone;
    // Backend updates User.email when a linked account exists (admin/self).
    if (widget.member.hasLoginAccount && email != _savedEmail) {
      payload['email'] = email;
    }
    if (!widget.member.isSiteCreator) {
      payload['relationship'] = _relationship;
    }
    final res = await context.read<FamilyApiService>().updateFamilyMember(
          widget.familyId,
          widget.member.id,
          payload,
        );
    final data = res.data;
    if (data is Map && data['member'] is Map) {
      final raw = Map<String, dynamic>.from(data['member'] as Map);
      raw['isAdmin'] = widget.member.isAdmin;
      raw['isOwner'] = widget.member.isOwner;
      raw['userId'] ??= widget.member.userId;
      raw['user_id'] ??= widget.member.userId;
      raw['status'] ??= widget.member.status;
      raw['invitePending'] = widget.member.invitePending;
      return FamilyMember.fromJson(raw);
    }

    final nextInfo = Map<String, dynamic>.from(widget.member.profileInfo);
    nextInfo['educations'] = educations;
    nextInfo['jobs'] = jobs;
    nextInfo['education'] =
        educations.isNotEmpty ? (educations.first['course'] ?? '') : '';
    nextInfo['occupation'] =
        jobs.isNotEmpty ? (jobs.first['title'] ?? '') : '';
    nextInfo['workplace'] =
        jobs.isNotEmpty ? (jobs.first['place'] ?? '') : '';
    nextInfo['bloodGroup'] = _blood;
    nextInfo['treeCardShow'] = _treeCardShow;
    nextInfo['occupationLabel'] = _occupationLabel.text.trim();
    nextInfo['occupation_label'] = _occupationLabel.text.trim();
    nextInfo['notes'] = _notes.text.trim();
    nextInfo['gender'] = _gender;
    if (_dob != null) nextInfo['dateOfBirth'] = _dob;
    if (_avatar != null && _avatar!.isNotEmpty) {
      nextInfo['avatar'] = _avatar;
      nextInfo['profileImage'] = _avatar;
    }
    if (phone.isNotEmpty) {
      nextInfo['phone'] = phone;
      nextInfo['contactNumber'] = phone;
    }
    nextInfo['location'] = _location.trim();
    nextInfo['displayName'] = _name.text.trim();
    nextInfo['name'] = _name.text.trim();

    return FamilyMember(
      id: widget.member.id,
      name: _name.text.trim(),
      userId: widget.member.userId,
      relationship: widget.member.isSiteCreator
          ? widget.member.relationship
          : _relationship,
      status: widget.member.status,
      email: email.isNotEmpty ? email : widget.member.email,
      phone: phone.isNotEmpty ? phone : widget.member.phone,
      avatar: _avatar ?? widget.member.avatar,
      gender: _gender.isEmpty ? widget.member.gender : _gender,
      location: _location.trim(),
      emailStatus: widget.member.emailStatus,
      joinedAt: widget.member.joinedAt,
      isAlive: widget.member.isAlive,
      isAdmin: widget.member.isAdmin,
      isOwner: widget.member.isOwner,
      invitePending: widget.member.invitePending,
      profileInfo: nextInfo,
    );
  }

  Future<void> _save() async {
    final phone = _phone.text.replaceAll(RegExp(r'\D'), '');
    final email = _email.text.trim();
    if (_name.text.trim().length < 2) {
      setState(() => _error = 'Enter a valid name.');
      return;
    }
    if (widget.member.hasLoginAccount) {
      final emailErr = Validators.email(email, required: false);
      if (emailErr != null) {
        setState(() => _error = emailErr);
        return;
      }
    }
    final needsPhone = widget.member.isAlive && phone.isNotEmpty;
    if (needsPhone && !isValidIndianMobile(phone)) {
      setState(() => _error = 'Enter a valid 10-digit mobile number.');
      return;
    }
    if (widget.member.isAlive &&
        widget.member.hasLoginAccount &&
        !isValidIndianMobile(phone)) {
      setState(() => _error = 'Enter a valid 10-digit mobile number.');
      return;
    }
    if (!widget.member.isSiteCreator && _relationship.trim().isEmpty) {
      setState(() => _error = 'Select a relationship.');
      return;
    }

    final phoneChanged = widget.member.hasLoginAccount &&
        _savedPhone.isNotEmpty &&
        phone.isNotEmpty &&
        phone != _savedPhone;

    if (phoneChanged) {
      final api = context.read<FamilyApiService>();
      final verified = await showPhoneChangeOtpDialog(
        context: context,
        phone: phone,
        description:
            'OTP will be sent to +91 $phone. After verify, this becomes their login number.',
        onRequestOtp: (p) async {
          await api.requestMemberPhoneChangeOtp(
            widget.familyId,
            widget.member.id,
            p,
          );
        },
        onVerifyOtp: (p, otp) async {
          await api.verifyMemberPhoneChangeOtp(
            widget.familyId,
            widget.member.id,
            p,
            otp,
          );
        },
      );
      if (!mounted) return;
      if (!verified) {
        setState(() => _phone.text = _savedPhone);
        return;
      }
      _savedPhone = phone;
    }

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final updated = await _persist(phone);
      if (!mounted) return;
      Navigator.pop(context, updated);
    } catch (e) {
      setState(() {
        _error = e.toString();
        _saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final canEditEmail = widget.member.hasLoginAccount;
    final choices = [
      ..._relationshipChoices,
      if (_relationship.isNotEmpty &&
          !_relationshipChoices.contains(_relationship) &&
          _relationship != 'SiteCreator')
        _relationship,
    ];

    return Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        bottom: MediaQuery.viewInsetsOf(context).bottom +
            16 +
            safeBottomInset(context),
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Edit Family Member', style: AppTheme.display(size: 20)),
            const SizedBox(height: 14),
            Center(
              child: Stack(
                children: [
                  CircleAvatar(
                    radius: 40,
                    backgroundColor: AppTheme.forest.withValues(alpha: 0.12),
                    backgroundImage: mediaUrl(_avatar) != null
                        ? NetworkImage(mediaUrl(_avatar)!)
                        : null,
                    child: mediaUrl(_avatar) == null
                        ? Text(
                            widget.member.name.isNotEmpty
                                ? widget.member.name[0].toUpperCase()
                                : '?',
                            style: AppTheme.display(size: 24),
                          )
                        : null,
                  ),
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: Material(
                      color: AppTheme.forest,
                      shape: const CircleBorder(),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: _uploadingPhoto ? null : _pickPhoto,
                        child: Padding(
                          padding: const EdgeInsets.all(6),
                          child: _uploadingPhoto
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(
                                  Icons.camera_alt,
                                  size: 14,
                                  color: Colors.white,
                                ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'Member Name'),
            ),
            const SizedBox(height: 10),
            if (canEditEmail)
              TextField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                autocorrect: false,
                decoration: const InputDecoration(
                  labelText: 'Member Email',
                  hintText: 'name@example.com',
                  helperText:
                      'Optional. Used for login recovery and family notices.',
                ),
              )
            else
              InputDecorator(
                decoration: const InputDecoration(
                  labelText: 'Member Email',
                  helperText:
                      'No login account yet — email can be set after they join.',
                ),
                child: Text(
                  'No personal email yet',
                  style: AppTheme.body(color: AppTheme.muted),
                ),
              ),
            const SizedBox(height: 10),
            if (widget.member.isSiteCreator)
              InputDecorator(
                decoration: const InputDecoration(
                  labelText: 'Relationship',
                  helperText: 'Family owner role is locked.',
                ),
                child: Text('SiteCreator', style: AppTheme.body()),
              )
            else
              DropdownButtonFormField<String>(
                value: choices.contains(_relationship) ? _relationship : null,
                decoration: const InputDecoration(labelText: 'Relationship'),
                items: [
                  for (final r in choices)
                    DropdownMenuItem(value: r, child: Text(r)),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _relationship = v);
                },
              ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              value: _gender.isEmpty ? null : _gender,
              decoration: const InputDecoration(labelText: 'Gender'),
              items: const [
                DropdownMenuItem(value: 'male', child: Text('Male')),
                DropdownMenuItem(value: 'female', child: Text('Female')),
              ],
              onChanged: (v) => setState(() => _gender = v ?? ''),
            ),
            const SizedBox(height: 10),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                _dob == null ? 'Date of birth' : 'DOB: $_dob',
                style: AppTheme.body(),
              ),
              trailing: const Icon(Icons.calendar_today, size: 18),
              onTap: () async {
                final now = DateTime.now();
                final initial = DateTime.tryParse(_dob ?? '') ??
                    DateTime(now.year - 25);
                final picked = await showDatePicker(
                  context: context,
                  initialDate: initial,
                  firstDate: DateTime(1900),
                  lastDate: now,
                );
                if (picked == null) return;
                setState(() {
                  _dob = DateFormat('yyyy-MM-dd').format(picked);
                });
              },
            ),
            DropdownButtonFormField<String>(
              value: _blood,
              decoration: const InputDecoration(labelText: 'Blood group'),
              items: [
                for (final b in _editBloodGroups)
                  DropdownMenuItem(value: b, child: Text(b)),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _blood = v);
              },
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              maxLength: 10,
              inputFormatters: indianMobileInputFormatters,
              decoration: InputDecoration(
                labelText: 'Phone',
                counterText: '${_phone.text.length}/10 digits',
                helperText: widget.member.hasLoginAccount
                    ? 'Changing login mobile needs OTP on the new number'
                    : null,
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 10),
            StateCitySelect(
              value: _location,
              onChanged: (v) => setState(() => _location = v),
            ),
            const SizedBox(height: 10),
            const Divider(height: 28),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Education',
                    style: AppTheme.body(weight: FontWeight.w800, size: 13),
                  ),
                ),
                TextButton.icon(
                  onPressed: _educations.length >= 8
                      ? null
                      : () => setState(
                            () => _educations.add(_EditPairFields('', '')),
                          ),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Add'),
                ),
              ],
            ),
            ..._educations.asMap().entries.map((e) {
              final i = e.key;
              final row = e.value;
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: row.a,
                        decoration: const InputDecoration(
                          labelText: 'Course / degree',
                          hintText: 'Course / degree',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: row.b,
                        decoration: const InputDecoration(
                          labelText: 'School / college',
                          hintText: 'School / college',
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Remove education',
                      onPressed: () => setState(() {
                        if (_educations.length <= 1) {
                          row.a.clear();
                          row.b.clear();
                        } else {
                          row.dispose();
                          _educations.removeAt(i);
                        }
                      }),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              );
            }),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Job',
                    style: AppTheme.body(weight: FontWeight.w800, size: 13),
                  ),
                ),
                TextButton.icon(
                  onPressed: _jobs.length >= 8
                      ? null
                      : () => setState(
                            () => _jobs.add(_EditPairFields('', '')),
                          ),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Add'),
                ),
              ],
            ),
            ..._jobs.asMap().entries.map((e) {
              final i = e.key;
              final row = e.value;
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: row.a,
                        decoration: const InputDecoration(
                          labelText: 'Job title',
                          hintText: 'Job title',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: row.b,
                        decoration: const InputDecoration(
                          labelText: 'Company / place',
                          hintText: 'Company / place',
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Remove job',
                      onPressed: () => setState(() {
                        if (_jobs.length <= 1) {
                          row.a.clear();
                          row.b.clear();
                        } else {
                          row.dispose();
                          _jobs.removeAt(i);
                        }
                      }),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              );
            }),
            const SizedBox(height: 8),
            Text(
              'Occupation',
              style: AppTheme.body(weight: FontWeight.w800, size: 13),
            ),
            const SizedBox(height: 6),
            TextField(
              controller: _occupationLabel,
              maxLength: 120,
              decoration: const InputDecoration(
                hintText: 'Businessman, Farmer, Homemaker, Student',
                counterText: '',
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Show on family tree',
              style: AppTheme.body(weight: FontWeight.w700, size: 13),
            ),
            Text(
              'Education, job title or occupation under the name on the tree card.',
              style: AppTheme.body(size: 12, color: AppTheme.muted),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              children: [
                for (final option in kTreeCardOptions)
                  ChoiceChip(
                    label: Text(option.$2),
                    selected: normalizeTreeCardShow(_treeCardShow) == option.$1,
                    onSelected: (_) =>
                        setState(() => _treeCardShow = option.$1),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _notes,
              decoration: const InputDecoration(labelText: 'Notes'),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: AppTheme.body(color: Colors.red, size: 13)),
            ],
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed:
                        _saving ? null : () => Navigator.pop(context),
                    child: const Text('Cancel'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppTheme.forest,
                    ),
                    onPressed: _saving ? null : _save,
                    child: _saving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Text('Save details'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
