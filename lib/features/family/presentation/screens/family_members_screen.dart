import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../app/router.dart';
import '../../../../app/theme.dart';
import '../../../../core/mixins/family_id_reload_mixin.dart';
import '../../../../core/utils/media_url.dart';
import '../../../../core/widgets/ft_branded_page.dart';
import '../../../../core/widgets/responsive.dart';
import '../../../auth/presentation/providers/auth_providers.dart';
import '../../data/family_api_service.dart';
import '../../data/models/family_models.dart';
import '../../domain/member_status_copy.dart';
import '../providers/family_providers.dart';
import '../widgets/no_family_view.dart';
import '../widgets/avatar_preview_dialog.dart';
import '../widgets/member_preview_sheet.dart';

class FamilyMembersScreen extends StatefulWidget {
  const FamilyMembersScreen({super.key});

  @override
  State<FamilyMembersScreen> createState() => _FamilyMembersScreenState();
}

class _FamilyMembersScreenState extends State<FamilyMembersScreen>
    with FamilyIdReloadMixin {
  final _search = TextEditingController();

  List<FamilyMember> _members = const [];
  List<Map<String, dynamic>> _pending = const [];
  List<Map<String, dynamic>> _joinRequests = const [];
  List<Map<String, dynamic>> _myInvites = const [];
  bool _loading = true;
  bool _isAdmin = false;
  String? _error;
  String? _busyId;
  String _membersTab = 'active'; // active | memorial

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
    _search.dispose();
    super.dispose();
  }

  bool _resolveAdmin(FamilySessionProvider session, AuthProvider auth) {
    final current = session.current;
    if (current == null) return false;
    if (current.isAdmin || current.isCreator) return true;
    final role = (current.role ?? '').toLowerCase();
    if (role == 'admin' || role == 'creator' || role == 'owner') return true;
    final rel = (current.relationship ?? '')
        .toLowerCase()
        .replaceAll(RegExp(r'[\s_-]+'), '');
    if (rel == 'sitecreator') return true;
    return auth.hasPermission('family.update') ||
        auth.hasPermission('family.admin');
  }

  List<FamilyMember> get _livingMembers =>
      _members.where((m) => m.isAlive).toList();

  List<FamilyMember> get _memorialMembers =>
      _members.where((m) => !m.isAlive).toList();

  List<FamilyMember> get _tabMembers =>
      _membersTab == 'memorial' ? _memorialMembers : _livingMembers;

  List<FamilyMember> get _filtered {
    final q = _search.text.trim().toLowerCase();
    final base = _tabMembers;
    if (q.isEmpty) return base;
    return base.where((m) {
      final hay =
          '${m.name} ${m.relationship ?? ''} ${m.displayEmail} ${m.phone ?? ''} ${m.status ?? ''}'
              .toLowerCase();
      return hay.contains(q);
    }).toList();
  }

  Future<void> _load() async {
    final session = context.read<FamilySessionProvider>();
    final auth = context.read<AuthProvider>();
    if (session.familyId == null) await session.loadMine();
    if (!mounted) return;
    final familyId = session.familyId;
    if (familyId == null) {
      setState(() {
        _loading = false;
        _error = 'No family selected';
        _members = const [];
        _pending = const [];
        _joinRequests = const [];
        _myInvites = const [];
      });
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
      _isAdmin = _resolveAdmin(session, auth);
    });

    try {
      final api = context.read<FamilyApiService>();
      var myInvites = <Map<String, dynamic>>[];
      try {
        final invRes = await api.listMyInvitations();
        final invData = invRes.data;
        List invList = const [];
        if (invData is Map && invData['invitations'] is List) {
          invList = invData['invitations'] as List;
        } else if (invData is List) {
          invList = invData;
        }
        myInvites = invList
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      } catch (_) {
        myInvites = const [];
      }

      final membersRes = await api.listFamilyMembers(familyId);
      if (!mounted) return;

      final data = membersRes.data is Map
          ? Map<String, dynamic>.from(membersRes.data as Map)
          : <String, dynamic>{};
      List rawMembers = const [];
      if (data['members'] is List) {
        rawMembers = data['members'] as List;
      } else if (membersRes.data is List) {
        rawMembers = membersRes.data as List;
      }
      final members = rawMembers
          .whereType<Map>()
          .map((e) => FamilyMember.fromJson(Map<String, dynamic>.from(e)))
          .toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

      final pending = (data['pendingInvitations'] is List)
          ? (data['pendingInvitations'] as List)
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList()
          : <Map<String, dynamic>>[];

      var joins = <Map<String, dynamic>>[];
      if (_isAdmin) {
        try {
          final jr = await api.listFamilyJoinRequests(familyId);
          final jdata = jr.data is Map
              ? Map<String, dynamic>.from(jr.data as Map)
              : <String, dynamic>{};
          if (jdata['requests'] is List) {
            joins = (jdata['requests'] as List)
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList();
          }
        } catch (_) {
          joins = const [];
        }
      }

      if (!mounted) return;
      setState(() {
        _members = members;
        _pending = pending;
        _joinRequests = joins;
        _myInvites = myInvites;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _acceptMyInvite(String invitationId) async {
    setState(() => _busyId = invitationId);
    try {
      await context.read<FamilyApiService>().acceptInvitation(invitationId);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Invitation accepted')),
      );
      await context.read<FamilySessionProvider>().loadMine();
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Accept failed: $e')),
      );
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _rejectMyInvite(String invitationId) async {
    setState(() => _busyId = invitationId);
    try {
      await context.read<FamilyApiService>().rejectInvitation(invitationId);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Invitation rejected')),
      );
      // Full refresh so provisional tree membership is cleared from this session
      await context.read<FamilySessionProvider>().loadMine();
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Reject failed: $e')),
      );
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _markMemorial(FamilyMember member) async {
    final familyId = context.read<FamilySessionProvider>().familyId;
    if (familyId == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Mark ${member.name} as not alive?'),
        content: const Text(
          'They stay on the family tree as a memorial.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFBE123C),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Mark memorial'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await context.read<FamilyApiService>().updateFamilyMember(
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
      if (!mounted) return;
      setState(() => _membersTab = 'memorial');
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$e')),
      );
    }
  }

  Future<void> _refreshSurfacesAfterStatusChange() async {
    final session = context.read<FamilySessionProvider>();
    try {
      await context.read<FamilyChatUnreadProvider>().refresh(
            families: session.families,
          );
    } catch (_) {}
  }

  Future<void> _toggleActive(FamilyMember member) async {
    final familyId = context.read<FamilySessionProvider>().familyId;
    if (familyId == null) return;
    final nextActive = !member.isMembershipActive;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          nextActive
              ? MemberStatusCopy.activateTitle(member.name)
              : MemberStatusCopy.deactivateTitle(member.name),
        ),
        content: Text(
          nextActive
              ? MemberStatusCopy.activateBody
              : MemberStatusCopy.deactivateBody,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: nextActive
                ? null
                : FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(nextActive ? 'Activate' : 'Deactivate'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      final res = await context.read<FamilyApiService>().setFamilyMemberStatus(
            familyId,
            member.id,
            nextActive,
          );
      if (!mounted) return;
      final message = MemberStatusCopy.successMessage(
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
                  onPressed: () => context.openShell('/family/relationship'),
                )
              : null,
        ),
      );
      await _refreshSurfacesAfterStatusChange();
      if (!mounted) return;
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$e')),
      );
    }
  }

  Future<void> _removeFromFamily(FamilyMember member) async {
    final familyId = context.read<FamilySessionProvider>().familyId;
    final meId = context.read<AuthProvider>().user?.id;
    if (familyId == null) return;
    if (member.isOwner ||
        member.isSiteCreator ||
        (meId != null && meId.isNotEmpty && member.userId == meId)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('The family creator cannot be deleted.')),
      );
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(MemberStatusCopy.deleteTitle(member.name)),
        content: const Text(MemberStatusCopy.deleteBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFBE123C),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete from family'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      final res = await context.read<FamilyApiService>().removeFamilyMember(
            familyId,
            member.id,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            MemberStatusCopy.deleteSuccessMessage(res.data, name: member.name),
          ),
        ),
      );
      await _refreshSurfacesAfterStatusChange();
      if (!mounted) return;
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$e')),
      );
    }
  }

  Future<void> _openMember(FamilyMember member) async {
    final familyId = context.read<FamilySessionProvider>().familyId;
    if (familyId == null) return;
    await showMemberPreviewSheet(
      context: context,
      member: member,
      familyId: familyId,
      isAdmin: _isAdmin,
      onChanged: _load,
    );
  }

  Future<void> _approveJoin(String requestId) async {
    final familyId = context.read<FamilySessionProvider>().familyId;
    if (familyId == null) return;
    setState(() => _busyId = requestId);
    try {
      await context
          .read<FamilyApiService>()
          .approveFamilyJoinRequest(familyId, requestId);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Join request approved')),
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Approve failed: $e')),
      );
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _rejectJoin(String requestId) async {
    final familyId = context.read<FamilySessionProvider>().familyId;
    if (familyId == null) return;
    setState(() => _busyId = requestId);
    try {
      await context
          .read<FamilyApiService>()
          .rejectFamilyJoinRequest(familyId, requestId);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Join request rejected')),
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Reject failed: $e')),
      );
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _resendInvite(String invitationId) async {
    setState(() => _busyId = invitationId);
    try {
      await context.read<FamilyApiService>().resendInviteOtp(invitationId);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Invitation OTP resent')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Resend failed: $e')),
      );
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _cancelInvite(String invitationId) async {
    setState(() => _busyId = invitationId);
    try {
      await context.read<FamilyApiService>().cancelInvitation(invitationId);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Invitation cancelled')),
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Cancel failed: $e')),
      );
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final familyName =
        context.watch<FamilySessionProvider>().current?.name ?? 'Family';
    final filtered = _filtered;

    return FtBrandedPage(
      title: 'Members',
      subtitle: 'People, invites & join requests · $familyName',
      actions: [
        IconButton(
          tooltip: 'Refresh',
          onPressed: _loading ? null : _load,
          icon: Icon(Icons.refresh_rounded, color: AppTheme.ink),
        ),
      ],
      body: ResponsiveBody(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : context.watch<FamilySessionProvider>().familyId == null
                ? const NoFamilyView()
            : _error != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_error!, textAlign: TextAlign.center),
                          const SizedBox(height: 12),
                          FilledButton(
                            onPressed: _load,
                            child: const Text('Retry'),
                          ),
                        ],
                      ),
                    ),
                  )
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView(
                      padding: EdgeInsets.fromLTRB(
                        16,
                        8,
                        16,
                        24 + MediaQuery.viewPaddingOf(context).bottom,
                      ),
                      children: [
                        if (_myInvites.isNotEmpty) ...[
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: AppTheme.amber50,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: AppTheme.amber200),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Invitations for you',
                                  style: AppTheme.body(
                                    weight: FontWeight.w800,
                                    color: const Color(0xFF78350F),
                                  ),
                                ),
                                const SizedBox(height: 10),
                                ..._myInvites.map((inv) {
                                  final id = (inv['id'] ?? '').toString();
                                  final busy = _busyId == id;
                                  return Container(
                                    width: double.infinity,
                                    margin: const EdgeInsets.only(bottom: 8),
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      color: AppTheme.card,
                                      borderRadius: BorderRadius.circular(12),
                                      border:
                                          Border.all(color: AppTheme.amber200),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '${inv['invitedBy'] ?? 'A family admin'} invited you to join ${inv['familyName'] ?? 'a family'} as ${inv['relationship'] ?? 'member'}',
                                          style: AppTheme.body(size: 13),
                                        ),
                                        const SizedBox(height: 8),
                                        Wrap(
                                          spacing: 8,
                                          children: [
                                            FilledButton(
                                              onPressed: busy
                                                  ? null
                                                  : () => _acceptMyInvite(id),
                                              child: busy
                                                  ? const SizedBox(
                                                      width: 16,
                                                      height: 16,
                                                      child:
                                                          CircularProgressIndicator(
                                                        strokeWidth: 2,
                                                      ),
                                                    )
                                                  : const Text('Accept'),
                                            ),
                                            OutlinedButton(
                                              onPressed: busy
                                                  ? null
                                                  : () => _rejectMyInvite(id),
                                              child: const Text('Reject'),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  );
                                }),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                        ],
                        Row(
                          children: [
                            Expanded(
                              child: _StatChip(
                                label: 'Members',
                                value: '${_members.length}',
                                color: AppTheme.forest,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _StatChip(
                                label: 'Invites',
                                value: '${_pending.length}',
                                color: const Color(0xFFD97706),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _StatChip(
                                label: 'Joins',
                                value: '${_joinRequests.length}',
                                color: const Color(0xFF2563EB),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        TextField(
                          controller: _search,
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            hintText: 'Search members…',
                            prefixIcon: const Icon(Icons.search_rounded),
                            filled: true,
                            fillColor: AppTheme.canvas,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: BorderSide(color: AppTheme.border),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: BorderSide(color: AppTheme.border),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        SegmentedButton<String>(
                          segments: [
                            ButtonSegment(
                              value: 'active',
                              label: Text('Active (${_livingMembers.length})'),
                              icon: const Icon(Icons.people_alt_outlined),
                            ),
                            ButtonSegment(
                              value: 'memorial',
                              label: Text(
                                'Memorial (${_memorialMembers.length})',
                              ),
                              icon: const Icon(Icons.local_florist_outlined),
                            ),
                          ],
                          selected: {_membersTab},
                          onSelectionChanged: (s) =>
                              setState(() => _membersTab = s.first),
                        ),
                        if (_isAdmin) ...[
                          const SizedBox(height: 18),
                          _SectionTitle(
                            title: 'Join requests',
                            count: _joinRequests.length,
                          ),
                          const SizedBox(height: 8),
                          if (_joinRequests.isEmpty)
                            const _EmptyHint(
                              text: 'No pending join requests.',
                            )
                          else
                            ..._joinRequests.map((r) {
                              final id = (r['id'] ?? '').toString();
                              final busy = _busyId == id;
                              final photo = mediaUrl(
                                (r['photoUrl'] ?? r['photo_url'])?.toString(),
                              );
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: FtSoftCard(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          AvatarPreviewTap(
                                            src: photo,
                                            name: (r['name'] ?? '').toString(),
                                            child: CircleAvatar(
                                              radius: 22,
                                              backgroundColor: AppTheme.forest
                                                  .withValues(alpha: 0.12),
                                              backgroundImage: photo != null
                                                  ? NetworkImage(photo)
                                                  : null,
                                              child: photo == null
                                                  ? Text(
                                                      ((r['name'] ?? '?')
                                                              .toString()
                                                              .isNotEmpty
                                                          ? (r['name']
                                                                  .toString()[0])
                                                              .toUpperCase()
                                                          : '?'),
                                                      style: AppTheme.body(
                                                        weight:
                                                            FontWeight.w800,
                                                        color: AppTheme.forest,
                                                      ),
                                                    )
                                                  : null,
                                            ),
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  (r['name'] ?? 'Requester')
                                                      .toString(),
                                                  style: AppTheme.body(
                                                    weight: FontWeight.w800,
                                                    size: 15,
                                                  ),
                                                ),
                                                if (realEmail(r['email'])
                                                    .isNotEmpty)
                                                  Text(
                                                    realEmail(r['email']),
                                                    style: AppTheme.body(
                                                      size: 12,
                                                      color: AppTheme.muted,
                                                    ),
                                                  ),
                                                if ((r['phone'] ?? '')
                                                    .toString()
                                                    .isNotEmpty)
                                                  Text(
                                                    r['phone'].toString(),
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
                                      if ((r['message'] ?? '')
                                          .toString()
                                          .trim()
                                          .isNotEmpty) ...[
                                        const SizedBox(height: 8),
                                        Text(
                                          r['message'].toString(),
                                          style: AppTheme.body(
                                            size: 13,
                                            color: AppTheme.muted,
                                          ),
                                        ),
                                      ],
                                      const SizedBox(height: 10),
                                      Row(
                                        children: [
                                          Expanded(
                                            child: FilledButton(
                                              onPressed: busy
                                                  ? null
                                                  : () => _approveJoin(id),
                                              style: FilledButton.styleFrom(
                                                backgroundColor:
                                                    AppTheme.forest,
                                              ),
                                              child: busy
                                                  ? const SizedBox(
                                                      width: 16,
                                                      height: 16,
                                                      child:
                                                          CircularProgressIndicator(
                                                        strokeWidth: 2,
                                                        color: Colors.white,
                                                      ),
                                                    )
                                                  : const Text('Approve'),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: OutlinedButton(
                                              onPressed: busy
                                                  ? null
                                                  : () => _rejectJoin(id),
                                              child: const Text('Reject'),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            }),
                          const SizedBox(height: 10),
                          _SectionTitle(
                            title: 'Pending invitations',
                            count: _pending.length,
                          ),
                          const SizedBox(height: 8),
                          if (_pending.isEmpty)
                            const _EmptyHint(
                              text: 'No pending invitations.',
                            )
                          else
                            ..._pending.map((inv) {
                              final id = (inv['id'] ?? '').toString();
                              final busy = _busyId == id;
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: FtSoftCard(
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              (inv['name'] ?? 'Invitee')
                                                  .toString(),
                                              style: AppTheme.body(
                                                weight: FontWeight.w800,
                                                size: 15,
                                              ),
                                            ),
                                            Text(
                                              [
                                                realEmail(inv['email']),
                                                inv['relationship'],
                                              ]
                                                  .where(
                                                    (e) =>
                                                        e != null &&
                                                        e
                                                            .toString()
                                                            .trim()
                                                            .isNotEmpty,
                                                  )
                                                  .join(' · '),
                                              style: AppTheme.body(
                                                size: 12,
                                                color: AppTheme.muted,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: 'Resend OTP',
                                        onPressed: busy
                                            ? null
                                            : () => _resendInvite(id),
                                        icon: const Icon(
                                          Icons.mark_email_read_outlined,
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: 'Cancel',
                                        onPressed: busy
                                            ? null
                                            : () => _cancelInvite(id),
                                        icon: const Icon(
                                          Icons.close_rounded,
                                          color: Color(0xFFE11D48),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            }),
                        ],
                        const SizedBox(height: 12),
                        _SectionTitle(
                          title: _membersTab == 'memorial'
                              ? 'Memorial'
                              : 'Active members',
                          count: filtered.length,
                        ),
                        const SizedBox(height: 8),
                        if (filtered.isEmpty)
                          _EmptyHint(
                            text: _membersTab == 'memorial'
                                ? 'No memorial members yet.'
                                : 'No members match your search.',
                          )
                        else
                          ...filtered.map((m) {
                            final avatar = mediaUrl(m.avatar);
                            final inactive = !m.isMembershipActive;
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: FtSoftCard(
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(16),
                                  onTap: () => _openMember(m),
                                  child: Row(
                                    children: [
                                      AvatarPreviewTap(
                                        src: avatar,
                                        name: m.name,
                                        child: CircleAvatar(
                                          radius: 22,
                                          backgroundColor: AppTheme.forest
                                              .withValues(alpha: 0.12),
                                          backgroundImage: avatar != null
                                              ? NetworkImage(avatar)
                                              : null,
                                          child: avatar == null
                                              ? Text(
                                                  m.name.isNotEmpty
                                                      ? m.name[0].toUpperCase()
                                                      : '?',
                                                  style: AppTheme.body(
                                                    weight: FontWeight.w800,
                                                    color: AppTheme.forest,
                                                  ),
                                                )
                                              : null,
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              m.name,
                                              style: AppTheme.body(
                                                weight: FontWeight.w800,
                                                size: 15,
                                              ),
                                            ),
                                            Text(
                                              [
                                                m.relationship ?? 'Member',
                                                if (!m.isAlive) 'Memorial',
                                                if (inactive) 'Inactive',
                                                if (m.isAdmin) 'Admin',
                                              ].join(' · '),
                                              style: AppTheme.body(
                                                size: 12,
                                                color: AppTheme.muted,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      if (_isAdmin && !m.isOwner)
                                        PopupMenuButton<String>(
                                          onSelected: (v) {
                                            if (v == 'memorial') {
                                              _markMemorial(m);
                                            } else if (v == 'toggle') {
                                              _toggleActive(m);
                                            } else if (v == 'delete') {
                                              _removeFromFamily(m);
                                            }
                                          },
                                          itemBuilder: (_) {
                                            final meId = context
                                                .read<AuthProvider>()
                                                .user
                                                ?.id;
                                            final canDelete = !m.isOwner &&
                                                !m.isSiteCreator &&
                                                (meId == null ||
                                                    meId.isEmpty ||
                                                    m.userId != meId);
                                            return [
                                              if (m.isAlive)
                                                const PopupMenuItem(
                                                  value: 'memorial',
                                                  child: Text('Mark memorial'),
                                                ),
                                              PopupMenuItem(
                                                value: 'toggle',
                                                child: Text(
                                                  m.isMembershipActive
                                                      ? 'Deactivate'
                                                      : 'Activate',
                                                ),
                                              ),
                                              if (canDelete)
                                                const PopupMenuItem(
                                                  value: 'delete',
                                                  child: Text(
                                                    'Delete from family',
                                                  ),
                                                ),
                                            ];
                                          },
                                        )
                                      else
                                        Icon(
                                          Icons.chevron_right_rounded,
                                          color: AppTheme.muted,
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          }),
                      ],
                    ),
                  ),
      ),
    );
  }
}

class _StatChip extends StatelessWidget {
  const _StatChip({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return FtSoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: AppTheme.display(size: 22, color: color),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: AppTheme.body(size: 11, color: AppTheme.muted),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, required this.count});

  final String title;
  final int count;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          title,
          style: AppTheme.body(weight: FontWeight.w800, size: 15),
        ),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: AppTheme.forest.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            '$count',
            style: AppTheme.body(
              size: 11,
              weight: FontWeight.w800,
              color: AppTheme.forest,
            ),
          ),
        ),
      ],
    );
  }
}

class _EmptyHint extends StatelessWidget {
  const _EmptyHint({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return FtSoftCard(
      child: Text(
        text,
        style: AppTheme.body(size: 13, color: AppTheme.muted),
      ),
    );
  }
}
