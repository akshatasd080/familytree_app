import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../app/theme.dart';
import '../../../../core/utils/media_url.dart';
import '../../../../core/utils/safe_bottom.dart';
import '../../data/family_api_service.dart';
import '../../data/models/family_models.dart';
import '../../domain/ego_tree.dart';
import '../../domain/family_graph_layout.dart';
import '../../domain/profile_privacy.dart';
import '../../domain/social_links.dart';
import 'avatar_preview_dialog.dart';
import 'member_preview_sheet.dart';
import 'social_badge.dart';

/// Web-parity profile panel opened from the Family Tree.
///
/// Use [fullScreen] when opening above an Android WebView (Root tree): a
/// translucent modal over a PlatformView leaves a black/stuck surface after
/// back. A full-screen opaque route avoids that.
Future<void> showTreeMemberProfileSheet({
  required BuildContext context,
  required FamilyMember member,
  required String familyId,
  required List<FamilyMember> members,
  required List<Map<String, dynamic>> relationships,
  required String? focusUserId,
  required String? meUserId,
  required bool isAdmin,
  required Future<void> Function() onChanged,
  VoidCallback? onShowTheirTree,
  VoidCallback? onChat,
  Future<void> Function(FamilyMember member)? onMakeAdmin,
  Future<void> Function(FamilyMember member)? onRemoveFromTree,
  ValueChanged<FamilyMember>? onOpenKin,
  String? treeRole,
  bool fullScreen = false,
}) {
  Widget buildSheet(BuildContext ctx) => _TreeMemberProfileSheet(
        member: member,
        familyId: familyId,
        members: members,
        relationships: relationships,
        focusUserId: focusUserId,
        meUserId: meUserId,
        isAdmin: isAdmin,
        onChanged: onChanged,
        onShowTheirTree: onShowTheirTree,
        onChat: onChat,
        onMakeAdmin: onMakeAdmin,
        onRemoveFromTree: onRemoveFromTree,
        onOpenKin: onOpenKin,
        treeRole: treeRole,
        fullScreen: fullScreen,
      );

  if (fullScreen) {
    return Navigator.of(context, rootNavigator: true).push<void>(
      PageRouteBuilder<void>(
        opaque: true,
        fullscreenDialog: true,
        barrierDismissible: false,
        pageBuilder: (ctx, animation, secondaryAnimation) => Scaffold(
          backgroundColor: AppTheme.canvas,
          body: SafeArea(child: buildSheet(ctx)),
        ),
        transitionsBuilder: (ctx, animation, secondaryAnimation, child) {
          return SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 1),
              end: Offset.zero,
            ).animate(
              CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
            ),
            child: child,
          );
        },
      ),
    );
  }

  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    useRootNavigator: true,
    backgroundColor: Colors.transparent,
    builder: buildSheet,
  );
}

class _TreeMemberProfileSheet extends StatefulWidget {
  const _TreeMemberProfileSheet({
    required this.member,
    required this.familyId,
    required this.members,
    required this.relationships,
    required this.focusUserId,
    required this.meUserId,
    required this.isAdmin,
    required this.onChanged,
    this.onShowTheirTree,
    this.onChat,
    this.onMakeAdmin,
    this.onRemoveFromTree,
    this.onOpenKin,
    this.treeRole,
    this.fullScreen = false,
  });

  final FamilyMember member;
  final String familyId;
  final List<FamilyMember> members;
  final List<Map<String, dynamic>> relationships;
  final String? focusUserId;
  final String? meUserId;
  final bool isAdmin;
  final Future<void> Function() onChanged;
  final VoidCallback? onShowTheirTree;
  final VoidCallback? onChat;
  final Future<void> Function(FamilyMember member)? onMakeAdmin;
  final Future<void> Function(FamilyMember member)? onRemoveFromTree;
  final ValueChanged<FamilyMember>? onOpenKin;
  final String? treeRole;
  final bool fullScreen;

  @override
  State<_TreeMemberProfileSheet> createState() =>
      _TreeMemberProfileSheetState();
}

class _TreeMemberProfileSheetState extends State<_TreeMemberProfileSheet> {
  String _tab = 'about';
  bool _photosLoading = false;
  List<Map<String, dynamic>> _photos = const [];
  late FamilyMember _member;

  @override
  void initState() {
    super.initState();
    _member = widget.member;
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadPhotos());
  }

  bool get _isMe {
    final me = widget.meUserId;
    if (me == null || me.isEmpty) return false;
    return _member.userId == me || _member.id == me;
  }

  Map<String, dynamic> get _enriched {
    final map = <String, dynamic>{
      'id': _member.id,
      'userId': _member.userId,
      'user_id': _member.userId,
      'name': _member.name,
      'relationship': _member.relationship,
      'avatar': _member.avatar,
      'gender': _member.gender,
      'location': _member.location,
      'phone': _member.phone,
      'email': _member.email,
      'profileInfo': _member.profileInfo,
      'profile_info': _member.profileInfo,
    };
    return enrichMemberProfile(map);
  }

  String get _roleLabel {
    final role = (widget.treeRole ?? '').trim();
    if (role.isNotEmpty) return role;
    final rel = (_member.relationship ?? '').trim();
    if (rel.isNotEmpty &&
        rel.toLowerCase().replaceAll(RegExp(r'[\s_-]+'), '') != 'sitecreator') {
      return rel;
    }
    return 'Family';
  }

  Map<String, List<FamilyMember>> get _kin {
    final maps = widget.members
        .map(
          (m) => <String, dynamic>{
            'id': m.id,
            'userId': m.userId,
            'user_id': m.userId,
            'name': m.name,
            'relationship': m.relationship,
            'avatar': m.avatar,
            'gender': m.gender,
            'profileInfo': m.profileInfo,
            'profile_info': m.profileInfo,
          },
        )
        .toList();
    final layout = buildFamilyLayout(
      maps,
      widget.relationships,
      widget.focusUserId,
    );
    final raw = layout.kinOf(_member.id);
    final byId = {for (final m in widget.members) m.id: m};
    List<FamilyMember> resolve(String key) {
      final list = raw[key] ?? const <MemberMap>[];
      final out = <FamilyMember>[];
      for (final item in list) {
        final id = (item['id'] ?? '').toString();
        final found = byId[id];
        if (found != null) {
          out.add(found);
        } else {
          out.add(FamilyMember.fromJson(item));
        }
      }
      return out;
    }

    return {
      'Parents': resolve('parents'),
      'Spouse': resolve('spouses'),
      'Children': resolve('children'),
      'Siblings': resolve('siblings'),
    };
  }

  Future<void> _loadPhotos() async {
    final userId = _member.userId;
    if (userId == null || userId.isEmpty) return;
    setState(() => _photosLoading = true);
    try {
      final res = await context.read<FamilyApiService>().listFamilyMedia(
            widget.familyId,
            params: {'authorId': userId},
          );
      final data = res.data;
      List list = const [];
      if (data is Map && data['media'] is List) {
        list = data['media'] as List;
      } else if (data is List) {
        list = data;
      }
      final photos = list
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .where((e) {
            final author = (e['userId'] ??
                    e['user_id'] ??
                    e['authorId'] ??
                    e['uploadedBy'] ??
                    '')
                .toString();
            return author.isEmpty || author == userId;
          })
          .toList();
      if (!mounted) return;
      setState(() => _photos = photos);
    } catch (_) {
      if (!mounted) return;
      setState(() => _photos = const []);
    } finally {
      if (mounted) setState(() => _photosLoading = false);
    }
  }

  Future<void> _toggleAdmin() async {
    final fn = widget.onMakeAdmin;
    if (fn == null) return;
    await fn(_member);
    if (!mounted) return;
    setState(() {
      _member = _member.copyWith(isAdmin: !_member.isAdmin);
    });
  }

  List<Map<String, dynamic>> get _treeLinks {
    final id = _member.id;
    final byId = {for (final m in widget.members) m.id: m};
    final byPair = <String, Map<String, dynamic>>{};
    for (final edge in widget.relationships) {
      final edgeId = (edge['id'] ?? '').toString();
      if (edgeId.isEmpty) continue;
      final source = (edge['source'] ?? edge['from'] ?? '').toString();
      final target = (edge['target'] ?? edge['to'] ?? '').toString();
      if (source != id && target != id) continue;
      final otherId = source == id ? target : source;
      final pairKey = source.compareTo(target) < 0
          ? '$source|$target'
          : '$target|$source';
      final existing = byPair[pairKey];
      if (existing == null || source == id) {
        byPair[pairKey] = {
          'edge': edge,
          'edgeId': edgeId,
          'type': (edge['type'] ?? edge['relationshipType'] ?? 'related')
              .toString()
              .toLowerCase(),
          'otherName': byId[otherId]?.name ?? 'Family member',
          'otherId': otherId,
          'fromSelf': source == id,
        };
      }
    }
    final links = byPair.values.toList()
      ..sort((a, b) {
        final t = (a['type'] as String).compareTo(b['type'] as String);
        if (t != 0) return t;
        return (a['otherName'] as String)
            .compareTo(b['otherName'] as String);
      });
    return links;
  }

  Future<void> _confirmUnlink(Map<String, dynamic> link) async {
    final edgeId = (link['edgeId'] ?? '').toString();
    if (edgeId.isEmpty || !widget.isAdmin) return;
    final type = (link['type'] ?? 'relation').toString().replaceAll('_', ' ');
    final otherName = (link['otherName'] ?? 'this person').toString();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Unlink relationship'),
        content: Text(
          'Unlink $type with $otherName? Only admins can unlink.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Unlink'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await context
          .read<FamilyApiService>()
          .deleteFamilyRelationship(widget.familyId, edgeId);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Relationship unlinked')),
      );
      Navigator.pop(context);
      await widget.onChanged();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$e')),
      );
    }
  }

  Future<void> _openTreeLinks() async {
    final links = _treeLinks;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: AppTheme.canvas,
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Tree links', style: AppTheme.display(size: 20)),
                const SizedBox(height: 4),
                Text(
                  'Links for ${_member.name}. Only admins can unlink.',
                  style: AppTheme.body(size: 12, color: AppTheme.muted),
                ),
                const SizedBox(height: 12),
                if (links.isEmpty)
                  Text(
                    'No tree links left for this person.',
                    style: AppTheme.body(size: 13, color: AppTheme.muted),
                  )
                else
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: links.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (_, i) {
                        final link = links[i];
                        final type =
                            (link['type'] as String).replaceAll('_', ' ');
                        final other = link['otherName'] as String;
                        final fromSelf = link['fromSelf'] == true;
                        return Container(
                          padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: AppTheme.borderSoft),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text.rich(
                                  TextSpan(
                                    style: AppTheme.body(size: 13),
                                    children: fromSelf
                                        ? [
                                            TextSpan(
                                              text: type,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w800,
                                              ),
                                            ),
                                            const TextSpan(text: ' of '),
                                            TextSpan(
                                              text: other,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ]
                                        : [
                                            TextSpan(
                                              text: other,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                            const TextSpan(text: ' is their '),
                                            TextSpan(
                                              text: type,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w800,
                                              ),
                                            ),
                                          ],
                                  ),
                                ),
                              ),
                              TextButton(
                                onPressed: () {
                                  Navigator.pop(ctx);
                                  _confirmUnlink(link);
                                },
                                child: const Text(
                                  'Unlink',
                                  style: TextStyle(color: Colors.redAccent),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _openEditDetails() async {
    if (!(widget.isAdmin || _isMe)) return;
    final updated = await showMemberEditSheet(
      context: context,
      member: _member,
      familyId: widget.familyId,
    );
    if (!mounted || updated == null) return;
    setState(() => _member = updated);
    await widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final enriched = _enriched;
    final url = mediaUrl(_member.avatar);
    final privacy = privacyOfMember(profileInfo: _member.profileInfo);
    final canSeePrivate = canSeePrivateFields(
      isAdmin: widget.isAdmin,
      isSelf: _isMe,
    );
    final phonePrivate = isFieldPrivate(
      privacy,
      'phone',
      canSeePrivate: canSeePrivate,
    );
    final dobPrivate = isFieldPrivate(
      privacy,
      'dateOfBirth',
      canSeePrivate: canSeePrivate,
    );
    final educationPrivate = isFieldPrivate(
      privacy,
      'education',
      canSeePrivate: canSeePrivate,
    );
    final jobPrivate = isFieldPrivate(
      privacy,
      'job',
      canSeePrivate: canSeePrivate,
    );
    final bloodPrivate = isFieldPrivate(
      privacy,
      'bloodGroup',
      canSeePrivate: canSeePrivate,
    );
    final phone = (_member.phone ?? enriched['phone'] ?? '')
        .toString()
        .trim();
    final email = _member.displayEmail;
    final location = (_member.location ?? '').trim();
    final dob = (enriched['dateOfBirth'] ??
            _member.profileInfo['dateOfBirth'] ??
            '')
        .toString()
        .trim();
    final blood = (enriched['bloodGroup'] ?? '').toString().trim();
    final educations = (enriched['educations'] is List)
        ? (enriched['educations'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .where((e) =>
                (e['course'] ?? '').toString().isNotEmpty ||
                (e['school'] ?? '').toString().isNotEmpty)
            .toList()
        : <Map<String, dynamic>>[];
    final jobs = (enriched['jobs'] is List)
        ? (enriched['jobs'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .where((e) =>
                (e['title'] ?? '').toString().isNotEmpty ||
                (e['place'] ?? '').toString().isNotEmpty)
            .toList()
        : <Map<String, dynamic>>[];
    final educationText = (enriched['education'] ?? '').toString().trim();
    final occupation = (enriched['occupation'] ?? '').toString().trim();
    final workplace = (enriched['workplace'] ?? '').toString().trim();
    final about = (enriched['about'] ??
            _member.profileInfo['about'] ??
            '')
        .toString()
        .trim();
    final genderRaw = (_member.gender ?? enriched['gender'] ?? '')
        .toString()
        .trim();
    final genderLabel = genderRaw.isEmpty
        ? ''
        : '${genderRaw[0].toUpperCase()}${genderRaw.substring(1).toLowerCase()}';
    final age = () {
      final dt = DateTime.tryParse(dob);
      if (dt == null) return null;
      final now = DateTime.now();
      var years = now.year - dt.year;
      if (now.month < dt.month ||
          (now.month == dt.month && now.day < dt.day)) {
        years -= 1;
      }
      return years >= 0 ? years : null;
    }();
    final kin = _kin;
    final kinRows = kin.entries.where((e) => e.value.isNotEmpty).toList();
    final canAdmin = widget.isAdmin &&
        _member.hasLoginAccount &&
        !_member.isOwner &&
        !_isMe;
    final canRemove = widget.isAdmin &&
        widget.onRemoveFromTree != null &&
        !_member.isOwner &&
        !_isMe;
    final treeLinks = _treeLinks;
    final canChat = widget.onChat != null &&
        _member.hasLoginAccount &&
        !_isMe &&
        _member.isAlive;
    final phoneLabel = phone.isNotEmpty
        ? phone
        : privateOrEmptyLabel(
            isPrivate: phonePrivate,
            emptyLabel: 'Mobile not added',
          );
    final dobLabel = dob.isNotEmpty
        ? dob
        : privateOrEmptyLabel(
            isPrivate: dobPrivate,
            emptyLabel: 'Date of birth not added',
          );

    final sheetBody = Column(
              children: [
                Container(
                  color: AppTheme.canvas,
                  padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
                  child: Row(
                    children: [
                      if (!widget.fullScreen)
                        Icon(Icons.drag_handle, size: 18, color: AppTheme.muted),
                      if (!widget.fullScreen) const SizedBox(width: 6),
                      if (widget.fullScreen)
                        IconButton(
                          tooltip: 'Back',
                          onPressed: () => Navigator.pop(context),
                          icon: const Icon(Icons.arrow_back, size: 20),
                        ),
                      Expanded(
                        child: Text(
                          'Profile',
                          style: AppTheme.body(
                            size: 12,
                            weight: FontWeight.w700,
                            color: AppTheme.muted,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close',
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.close, size: 20),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          AvatarPreviewTap(
                            src: url,
                            name: _member.name,
                            child: CircleAvatar(
                              radius: 30,
                              backgroundColor:
                                  AppTheme.forest.withValues(alpha: 0.12),
                              backgroundImage:
                                  url != null ? NetworkImage(url) : null,
                              child: url == null
                                  ? Text(
                                      _member.name.isNotEmpty
                                          ? _member.name[0].toUpperCase()
                                          : '?',
                                      style: AppTheme.display(
                                        size: 22,
                                        color: AppTheme.forest,
                                      ),
                                    )
                                  : null,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      _member.name,
                                      style: AppTheme.display(size: 20),
                                    ),
                                    for (final f in kSocialFields)
                                      if ((enriched[f.key] ?? '')
                                          .toString()
                                          .trim()
                                          .isNotEmpty)
                                        SocialBadge(
                                          network: f.key,
                                          size: 24,
                                          url: enriched[f.key]
                                              .toString()
                                              .trim(),
                                          label: f.label,
                                        ),
                                    if (_isMe)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFFBBF24),
                                          borderRadius:
                                              BorderRadius.circular(999),
                                        ),
                                        child: const Text(
                                          'YOU',
                                          style: TextStyle(
                                            fontSize: 9,
                                            fontWeight: FontWeight.w800,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                    if (_member.isAdmin)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFE0F2FE),
                                          borderRadius:
                                              BorderRadius.circular(999),
                                          border: Border.all(
                                            color: const Color(0xFFBAE6FD),
                                          ),
                                        ),
                                        child: Text(
                                          _member.isOwner ? 'OWNER' : 'ADMIN',
                                          style: const TextStyle(
                                            fontSize: 9,
                                            fontWeight: FontWeight.w800,
                                            color: Color(0xFF0369A1),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFECFDF5),
                                        borderRadius: BorderRadius.circular(999),
                                      ),
                                      child: Text(
                                        _roleLabel,
                                        style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xFF047857),
                                        ),
                                      ),
                                    ),
                                    if (!_member.isAlive)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 3,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFF1E293B),
                                          borderRadius:
                                              BorderRadius.circular(999),
                                        ),
                                        child: const Text(
                                          'Memorial',
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w700,
                                            color: Colors.white,
                                          ),
                                        ),
                                      )
                                    else
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 3,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFECFDF5),
                                          borderRadius:
                                              BorderRadius.circular(999),
                                          border: Border.all(
                                            color: const Color(0xFFD1FAE5),
                                          ),
                                        ),
                                        child: const Text(
                                          'Living',
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w700,
                                            color: Color(0xFF065F46),
                                          ),
                                        ),
                                      ),
                                    if (genderLabel.isNotEmpty)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 3,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFF0F9FF),
                                          borderRadius:
                                              BorderRadius.circular(999),
                                          border: Border.all(
                                            color: const Color(0xFFE0F2FE),
                                          ),
                                        ),
                                        child: Text(
                                          genderLabel,
                                          style: const TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w700,
                                            color: Color(0xFF0369A1),
                                          ),
                                        ),
                                      ),
                                    if (age != null && !dobPrivate)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 3,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFF8FAFC),
                                          borderRadius:
                                              BorderRadius.circular(999),
                                          border: Border.all(
                                            color: const Color(0xFFE2E8F0),
                                          ),
                                        ),
                                        child: Text(
                                          '$age yrs',
                                          style: const TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w700,
                                            color: Color(0xFF475569),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (widget.isAdmin ||
                          _isMe ||
                          canAdmin ||
                          canRemove ||
                          (widget.isAdmin && treeLinks.isNotEmpty)) ...[
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            if (widget.isAdmin || _isMe)
                              ActionChip(
                                avatar: Icon(
                                  Icons.edit_outlined,
                                  size: 16,
                                  color: AppTheme.forest,
                                ),
                                label: Text(
                                  widget.isAdmin ? 'Edit profile' : 'Edit details',
                                  style: AppTheme.body(
                                    size: 11,
                                    weight: FontWeight.w700,
                                  ),
                                ),
                                backgroundColor: Colors.white,
                                side: BorderSide(color: AppTheme.borderSoft),
                                onPressed: _openEditDetails,
                              ),
                            if (canAdmin)
                              ActionChip(
                                avatar: const Icon(
                                  Icons.shield_outlined,
                                  size: 16,
                                  color: Color(0xFF0369A1),
                                ),
                                label: Text(
                                  _member.isAdmin
                                      ? 'Remove admin'
                                      : 'Make admin',
                                  style: AppTheme.body(
                                    size: 11,
                                    weight: FontWeight.w700,
                                  ),
                                ),
                                backgroundColor: _member.isAdmin
                                    ? AppTheme.forest.withValues(alpha: 0.12)
                                    : Colors.white,
                                side: BorderSide(
                                  color: _member.isAdmin
                                      ? AppTheme.forest
                                      : const Color(0xFF7DD3FC),
                                ),
                                onPressed: _toggleAdmin,
                              ),
                            if (canRemove)
                              ActionChip(
                                avatar: const Icon(
                                  Icons.person_remove_outlined,
                                  size: 16,
                                  color: Color(0xFFBE123C),
                                ),
                                label: Text(
                                  'Remove from tree',
                                  style: AppTheme.body(
                                    size: 11,
                                    weight: FontWeight.w700,
                                    color: const Color(0xFFBE123C),
                                  ),
                                ),
                                backgroundColor: const Color(0xFFFFF1F2),
                                side: const BorderSide(
                                  color: Color(0xFFFECDD3),
                                ),
                                onPressed: () async {
                                  final fn = widget.onRemoveFromTree;
                                  if (fn == null) return;
                                  await fn(_member);
                                },
                              ),
                            if (widget.isAdmin && treeLinks.isNotEmpty)
                              ActionChip(
                                avatar: Icon(
                                  Icons.link_rounded,
                                  size: 16,
                                  color: AppTheme.forest,
                                ),
                                label: Text(
                                  'Tree links (${treeLinks.length})',
                                  style: AppTheme.body(
                                    size: 11,
                                    weight: FontWeight.w700,
                                  ),
                                ),
                                backgroundColor: Colors.white,
                                side: BorderSide(color: AppTheme.borderSoft),
                                onPressed: _openTreeLinks,
                              ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 12),
                      _InfoRow(
                        icon: Icons.place_outlined,
                        value: location.isEmpty ? 'Location not added' : location,
                        muted: location.isEmpty,
                      ),
                      _InfoRow(
                        icon: Icons.phone_outlined,
                        value: phoneLabel,
                        muted: phone.isEmpty,
                      ),
                      if (email.isNotEmpty)
                        _InfoRow(icon: Icons.mail_outline, value: email),
                      _InfoRow(
                        icon: Icons.cake_outlined,
                        value: dobLabel,
                        muted: dob.isEmpty,
                      ),
                      const SizedBox(height: 12),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (final tab in [
                              (
                                'about',
                                'About Me',
                                Icons.chat_bubble_outline,
                              ),
                              (
                                'family',
                                kinRows.isEmpty
                                    ? 'Family'
                                    : 'Family (${kinRows.fold<int>(0, (n, r) => n + r.value.length)})',
                                Icons.groups_outlined,
                              ),
                              (
                                'education',
                                'Education',
                                Icons.school_outlined,
                              ),
                              (
                                'photos',
                                'Photos',
                                Icons.photo_library_outlined,
                              ),
                              ('job', 'Job', Icons.work_outline),
                              (
                                'blood',
                                'Blood group',
                                Icons.water_drop_outlined,
                              ),
                            ])
                              Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: ChoiceChip(
                                  label: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(tab.$3, size: 14),
                                      const SizedBox(width: 4),
                                      Text(tab.$2),
                                    ],
                                  ),
                                  selected: _tab == tab.$1,
                                  selectedColor: AppTheme.forest,
                                  labelStyle: TextStyle(
                                    color: _tab == tab.$1
                                        ? Colors.black
                                        : AppTheme.muted,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 11,
                                  ),
                                  onSelected: (_) =>
                                      setState(() => _tab = tab.$1),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        constraints: const BoxConstraints(minHeight: 140),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppTheme.softFill,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: AppTheme.borderSoft),
                        ),
                        child: _buildTabBody(
                          about: about,
                          educations: educations,
                          educationText: educationText,
                          educationPrivate: educationPrivate,
                          jobs: jobs,
                          occupation: occupation,
                          workplace: workplace,
                          jobPrivate: jobPrivate,
                          blood: blood,
                          bloodPrivate: bloodPrivate,
                          kinRows: kinRows,
                          canEdit: widget.isAdmin || _isMe,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  width: double.infinity,
                  padding: EdgeInsets.fromLTRB(
                    16,
                    10,
                    16,
                    16 + safeBottomInset(context),
                  ),
                  color: AppTheme.cream,
                  child: Column(
                    children: [
                      if (widget.isAdmin || _isMe)
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: AppTheme.forest,
                              foregroundColor: Colors.black,
                              iconColor: Colors.black,
                            ),
                            onPressed: _openEditDetails,
                            icon: const Icon(Icons.edit_outlined),
                            label: Text(
                              widget.isAdmin ? 'Edit profile' : 'Edit details',
                            ),
                          ),
                        ),
                      if (widget.onShowTheirTree != null &&
                          _member.hasLoginAccount &&
                          !_isMe) ...[
                        const SizedBox(height: 8),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF334155),
                              foregroundColor: Colors.white,
                              iconColor: Colors.white,
                            ),
                            onPressed: () {
                              Navigator.pop(context);
                              widget.onShowTheirTree!();
                            },
                            icon: const Icon(Icons.account_tree_outlined),
                            label: const Text('Show their tree'),
                          ),
                        ),
                      ],
                      if (canChat) ...[
                        const SizedBox(height: 8),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF1E293B),
                              foregroundColor: Colors.white,
                              iconColor: Colors.white,
                            ),
                            onPressed: () {
                              Navigator.pop(context);
                              widget.onChat!();
                            },
                            icon: const Icon(Icons.chat_bubble_outline),
                            label: const Text('Chat'),
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('Close'),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
    );

    if (widget.fullScreen) {
      return Material(
        color: AppTheme.card,
        child: sheetBody,
      );
    }

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Align(
        alignment: Alignment.bottomCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 560,
            maxHeight: MediaQuery.sizeOf(context).height * 0.92,
          ),
          child: Material(
            color: AppTheme.card,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
            clipBehavior: Clip.antiAlias,
            child: sheetBody,
          ),
        ),
      ),
    );
  }

  Widget _buildTabBody({
    required String about,
    required List<Map<String, dynamic>> educations,
    required String educationText,
    required bool educationPrivate,
    required List<Map<String, dynamic>> jobs,
    required String occupation,
    required String workplace,
    required bool jobPrivate,
    required String blood,
    required bool bloodPrivate,
    required List<MapEntry<String, List<FamilyMember>>> kinRows,
    required bool canEdit,
  }) {
    switch (_tab) {
      case 'about':
        if (about.isEmpty) {
          return const _EmptyTab(
            icon: Icons.chat_bubble_outline,
            message: 'No About Me added',
            hint: 'This member has not added a personal introduction yet.',
          );
        }
        return Text(
          about,
          style: AppTheme.body(
            size: 13,
            color: AppTheme.ink,
            height: 1.5,
          ),
        );
      case 'family':
        if (kinRows.isEmpty) {
          return const _EmptyTab(
            icon: Icons.groups_outlined,
            message: 'No family links yet',
            hint: 'Parents, spouse, children and siblings will show here.',
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final row in kinRows) ...[
              Text(
                row.key.toUpperCase(),
                style: AppTheme.body(
                  size: 11,
                  weight: FontWeight.w800,
                  color: AppTheme.muted,
                ),
              ),
              const SizedBox(height: 6),
              for (final person in row.value)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Material(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: widget.onOpenKin == null
                          ? null
                          : () {
                              Navigator.pop(context);
                              widget.onOpenKin!(person);
                            },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        child: Row(
                          children: [
                            CircleAvatar(
                              radius: 16,
                              backgroundColor:
                                  AppTheme.forest.withValues(alpha: 0.12),
                              backgroundImage: mediaUrl(person.avatar) != null
                                  ? NetworkImage(mediaUrl(person.avatar)!)
                                  : null,
                              child: mediaUrl(person.avatar) == null
                                  ? Text(
                                      person.name.isNotEmpty
                                          ? person.name[0].toUpperCase()
                                          : '?',
                                      style: const TextStyle(fontSize: 12),
                                    )
                                  : null,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                person.name,
                                style: AppTheme.body(
                                  size: 13,
                                  weight: FontWeight.w700,
                                ),
                              ),
                            ),
                            if (widget.onOpenKin != null)
                              Icon(
                                Icons.chevron_right_rounded,
                                color: AppTheme.muted,
                                size: 18,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 8),
            ],
          ],
        );
      case 'photos':
        if (_photosLoading) {
          return const Center(child: CircularProgressIndicator());
        }
        if (_photos.isEmpty) {
          return const _EmptyTab(
            icon: Icons.photo_library_outlined,
            message: 'No photos yet',
            hint: 'Shared album photos will appear in this gallery.',
          );
        }
        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: _photos.length,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            crossAxisSpacing: 6,
            mainAxisSpacing: 6,
          ),
          itemBuilder: (_, i) {
            final photo = _photos[i];
            final path = (photo['filePath'] ??
                    photo['file_path'] ??
                    photo['url'] ??
                    photo['path'] ??
                    '')
                .toString();
            final src = mediaUrl(path);
            return ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: src == null
                  ? Container(color: AppTheme.softFill)
                  : Image.network(src, fit: BoxFit.cover),
            );
          },
        );
      case 'job':
        if (jobPrivate) {
          return const _EmptyTab(
            icon: Icons.lock_outline,
            message: 'Job is private',
            hint: 'Only this member and admins can view work details.',
          );
        }
        final jobRows = jobs.isNotEmpty
            ? jobs
            : (occupation.isNotEmpty || workplace.isNotEmpty)
                ? [
                    <String, dynamic>{
                      'title': occupation,
                      'place': workplace,
                    },
                  ]
                : const <Map<String, dynamic>>[];
        if (jobRows.isNotEmpty) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'WORK',
                      style: AppTheme.body(
                        size: 11,
                        weight: FontWeight.w800,
                        color: AppTheme.muted,
                      ),
                    ),
                  ),
                  if (canEdit)
                    TextButton.icon(
                      onPressed: _openEditDetails,
                      icon: const Icon(Icons.edit_outlined, size: 14),
                      label: const Text('Edit'),
                      style: TextButton.styleFrom(
                        foregroundColor: AppTheme.forest,
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                ],
              ),
              for (final job in jobRows)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppTheme.borderSoft),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFF7ED),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(
                            Icons.work_outline,
                            size: 16,
                            color: Color(0xFFB45309),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                (job['title'] ?? '—').toString().isEmpty
                                    ? '—'
                                    : job['title'].toString(),
                                style: AppTheme.body(
                                  size: 13,
                                  weight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                (job['place'] ?? '').toString().isEmpty
                                    ? 'Workplace not added'
                                    : job['place'].toString(),
                                style: AppTheme.body(
                                  size: 12,
                                  color: AppTheme.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          );
        }
        return _EmptyTab(
          icon: Icons.work_outline,
          message: 'No job yet',
          hint: 'Role and workplace will show here when added.',
          actionLabel: canEdit ? 'Add job' : null,
          onAction: canEdit ? _openEditDetails : null,
        );
      case 'blood':
        if (bloodPrivate && blood.isEmpty) {
          return const _EmptyTab(
            icon: Icons.water_drop_outlined,
            message: 'Blood group is private',
          );
        }
        if (blood.isNotEmpty) {
          return Column(
            children: [
              if (canEdit)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: _openEditDetails,
                    icon: const Icon(Icons.edit_outlined, size: 14),
                    label: const Text('Edit'),
                    style: TextButton.styleFrom(
                      foregroundColor: AppTheme.forest,
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                ),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 28),
                decoration: BoxDecoration(
                  color: AppTheme.dangerFill,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  children: [
                    const Icon(Icons.water_drop, color: Color(0xFFF43F5E)),
                    const SizedBox(height: 4),
                    Text(
                      'BLOOD GROUP',
                      style: AppTheme.body(
                        size: 10,
                        weight: FontWeight.w800,
                        color: const Color(0xFFFB7185),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(blood, style: AppTheme.display(size: 28)),
                  ],
                ),
              ),
            ],
          );
        }
        return _EmptyTab(
          icon: Icons.water_drop_outlined,
          message: 'Blood group not shared.',
          actionLabel: canEdit ? 'Add blood group' : null,
          onAction: canEdit ? _openEditDetails : null,
        );
      case 'education':
      default:
        if (educationPrivate) {
          return const _EmptyTab(
            icon: Icons.lock_outline,
            message: 'Education is private',
            hint: 'Only this member and admins can view education details.',
          );
        }
        final eduRows = educations.isNotEmpty
            ? educations
            : educationText.isNotEmpty
                ? [
                    <String, dynamic>{
                      'course': educationText,
                      'school': '',
                    },
                  ]
                : const <Map<String, dynamic>>[];
        if (eduRows.isNotEmpty) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'EDUCATION',
                      style: AppTheme.body(
                        size: 11,
                        weight: FontWeight.w800,
                        color: AppTheme.muted,
                      ),
                    ),
                  ),
                  if (canEdit)
                    TextButton.icon(
                      onPressed: _openEditDetails,
                      icon: const Icon(Icons.edit_outlined, size: 14),
                      label: const Text('Edit'),
                      style: TextButton.styleFrom(
                        foregroundColor: AppTheme.forest,
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                ],
              ),
              for (final edu in eduRows)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppTheme.borderSoft),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: const Color(0xFFECFDF5),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(
                            Icons.school_outlined,
                            size: 16,
                            color: Color(0xFF047857),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                (edu['course'] ?? '—').toString().isEmpty
                                    ? '—'
                                    : edu['course'].toString(),
                                style: AppTheme.body(
                                  size: 13,
                                  weight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                (edu['school'] ?? '').toString().isEmpty
                                    ? 'School not added'
                                    : edu['school'].toString(),
                                style: AppTheme.body(
                                  size: 12,
                                  color: AppTheme.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          );
        }
        return _EmptyTab(
          icon: Icons.school_outlined,
          message: 'No education yet',
          hint: 'Degrees and schools will show here when added.',
          actionLabel: canEdit ? 'Add education' : null,
          onAction: canEdit ? _openEditDetails : null,
        );
    }
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.icon,
    required this.value,
    this.muted = false,
  });

  final IconData icon;
  final String value;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: AppTheme.muted),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              value,
              style: AppTheme.body(
                size: 13,
                color: muted ? AppTheme.muted : AppTheme.ink,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyTab extends StatelessWidget {
  const _EmptyTab({
    required this.icon,
    required this.message,
    this.hint,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String message;
  final String? hint;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppTheme.borderSoft),
            ),
            child: Icon(icon, size: 18, color: AppTheme.forest),
          ),
          const SizedBox(height: 8),
          Text(
            message,
            textAlign: TextAlign.center,
            style: AppTheme.body(
              color: AppTheme.ink,
              size: 13,
              weight: FontWeight.w700,
            ),
          ),
          if (hint != null) ...[
            const SizedBox(height: 4),
            Text(
              hint!,
              textAlign: TextAlign.center,
              style: AppTheme.body(color: AppTheme.muted, size: 11),
            ),
          ],
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: AppTheme.forest,
                  minimumSize: const Size.fromHeight(36),
                ),
                onPressed: onAction,
                icon: const Icon(Icons.edit_outlined, size: 14),
                label: Text(actionLabel!),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
