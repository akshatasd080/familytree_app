import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../../../app/router.dart';
import '../../../../app/theme.dart';
import '../../../../core/mixins/family_id_reload_mixin.dart';
import '../../../../core/utils/media_url.dart';
import '../../../../core/utils/phone_utils.dart';
import '../../../../core/widgets/ft_widgets.dart';
import '../../../../core/widgets/responsive.dart';
import '../../../auth/presentation/providers/auth_providers.dart';
import '../../../family/data/family_api_service.dart';
import '../../../family/data/models/family_models.dart';
import '../../../family/domain/family_graph_layout.dart';
import '../../../family/presentation/providers/family_providers.dart';
import '../../../settings/presentation/providers/theme_settings_provider.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen>
    with FamilyIdReloadMixin {
  List<FamilyMember> _members = const [];
  List<Map<String, dynamic>> _invites = const [];
  List<Map<String, dynamic>> _notifications = const [];
  List<Map<String, dynamic>> _recentPosts = const [];
  int _photoCount = 0;
  int _generationCount = 0;
  int _upcomingEventCount = 0;
  String? _inviteBusyId;
  bool _loading = true;
  String? _error;

  final _createName = TextEditingController();
  String _createGender = '';
  bool _createBusy = false;
  final _familyQuery = TextEditingController();
  final _joinMessage = TextEditingController();
  List<Map<String, dynamic>> _familyResults = const [];
  Map<String, dynamic>? _selectedJoinFamily;
  bool _searchBusy = false;
  bool _joinBusy = false;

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
    _createName.dispose();
    _familyQuery.dispose();
    _joinMessage.dispose();
    super.dispose();
  }

  String _norm(String? rel) =>
      (rel ?? '').toLowerCase().replaceAll(RegExp(r'\s+'), '');

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final api = context.read<FamilyApiService>();
    final session = context.read<FamilySessionProvider>();
    try {
      await session.loadMine();
      final results = await Future.wait([
        api.listMyInvitations(),
        api.listNotifications(),
      ]);

      final familyId = session.familyId;
      if (familyId != null) {
        final familyResults = await Future.wait([
          api.listFamilyMembers(familyId),
          api.listFamilyMedia(familyId),
        ]);
        final mdata = familyResults[0].data;
        List list = const [];
        if (mdata is Map) {
          if (mdata['members'] is List) list = mdata['members'] as List;
        } else if (mdata is List) {
          list = mdata;
        }
        _members = list
            .whereType<Map>()
            .map((e) => FamilyMember.fromJson(Map<String, dynamic>.from(e)))
            .toList();

        final mediaData = familyResults[1].data;
        List mediaList = const [];
        if (mediaData is Map && mediaData['media'] is List) {
          mediaList = mediaData['media'] as List;
        } else if (mediaData is List) {
          mediaList = mediaData;
        }
        final mediaMaps = mediaList
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        _recentPosts = mediaMaps.take(8).toList();
        final counted = mediaData is Map
            ? (mediaData['photoCount'] ??
                mediaData['total'] ??
                mediaMaps
                    .where((e) =>
                        (e['filePath'] ?? e['file_path'] ?? e['url'] ?? '')
                            .toString()
                            .isNotEmpty)
                    .length)
            : mediaMaps.length;
        _photoCount = counted is int
            ? counted
            : int.tryParse(counted.toString()) ?? mediaMaps.length;

        List<FamilyMember> treeMembers = _members;
        var treeRels = const <Map<String, dynamic>>[];
        try {
          final treeRes = await api.getFamilyTree(
            familyId,
            params: {'scope': 'full'},
          );
          final treeData = treeRes.data;
          if (treeData is Map && treeData['members'] is List) {
            treeMembers = (treeData['members'] as List)
                .whereType<Map>()
                .map(
                  (e) => FamilyMember.fromJson(Map<String, dynamic>.from(e)),
                )
                .toList();
          }
          if (treeData is Map && treeData['relationships'] is List) {
            treeRels = (treeData['relationships'] as List)
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList();
          }
        } catch (_) {}
        _generationCount = _countTreeGenerations(treeMembers, treeRels);

        try {
          final eventsRes = await api.listFamilyEvents(familyId);
          final eventsData = eventsRes.data;
          List eventList = const [];
          if (eventsData is Map && eventsData['events'] is List) {
            eventList = eventsData['events'] as List;
          } else if (eventsData is List) {
            eventList = eventsData;
          }
          _upcomingEventCount = _countUpcomingEvents(
            eventList
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList(),
          );
        } catch (_) {
          _upcomingEventCount = 0;
        }
      } else {
        _members = const [];
        _recentPosts = const [];
        _photoCount = 0;
        _generationCount = 0;
        _upcomingEventCount = 0;
      }

      final inv = results[0].data;
      List invList = const [];
      if (inv is Map && inv['invitations'] is List) {
        invList = inv['invitations'] as List;
      } else if (inv is List) {
        invList = inv;
      }
      _invites = invList
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();

      final notif = results[1].data;
      List nList = const [];
      if (notif is Map && notif['notifications'] is List) {
        nList = notif['notifications'] as List;
      } else if (notif is List) {
        nList = notif;
      }
      _notifications = nList
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();

      if (mounted) {
        context.read<FamilyNoticesUnreadProvider>().refresh();
        context
            .read<FamilyChatUnreadProvider>()
            .refresh(families: session.families);
      }
    } catch (e) {
      _error = e.toString();
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  int _countTreeGenerations(
    List<FamilyMember> members,
    List<Map<String, dynamic>> relationships,
  ) {
    if (members.isEmpty) return 0;
    try {
      final maps = members
          .map(
            (m) => <String, dynamic>{
              'id': m.id,
              'name': m.name,
              'userId': m.userId,
              'relationship': m.relationship,
              'avatar': m.avatar,
              'gender': m.gender,
              'profileInfo': m.profileInfo,
            },
          )
          .toList();
      final layout = buildFamilyLayout(maps, relationships, null);
      final bands = layout.bands.length;
      if (bands > 0) return bands;
    } catch (_) {}
    return 1;
  }

  bool _isYearlyEvent(Map<String, dynamic> event) {
    final flag = event['repeatsYearly'] ?? event['repeats_yearly'];
    return flag == true || flag == 1 || flag == '1' || flag == 'true';
  }

  DateTime? _nextEventOccurrence(Map<String, dynamic> event, DateTime from) {
    final raw = (event['eventDate'] ?? event['event_date'] ?? '').toString();
    final match = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})').firstMatch(raw);
    if (match == null) return null;
    final month = int.tryParse(match.group(2) ?? '') ?? 0;
    final day = int.tryParse(match.group(3) ?? '') ?? 0;
    if (month < 1 || day < 1) return null;
    final fromDay = DateTime(from.year, from.month, from.day);
    if (!_isYearlyEvent(event)) {
      final year = int.tryParse(match.group(1) ?? '') ?? from.year;
      final when = DateTime(year, month, day);
      return !when.isBefore(fromDay) ? when : null;
    }
    var year = fromDay.year;
    for (var attempt = 0; attempt < 8; attempt++) {
      final when = DateTime(year, month, day);
      if (!when.isBefore(fromDay)) return when;
      year += 1;
    }
    return null;
  }

  int _countUpcomingEvents(List<Map<String, dynamic>> events) {
    final start = DateTime.now();
    final from = DateTime(start.year, start.month, start.day);
    var count = 0;
    for (final event in events) {
      final when = _nextEventOccurrence(event, from);
      if (when != null && when.year == from.year) count += 1;
    }
    return count;
  }

  Future<void> _openCreateFamily() async {
    _createName.clear();
    _createGender = '';
    _createBusy = false;
    final created = await showDialog<bool>(
      context: context,
      barrierDismissible: !_createBusy,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialog) {
            return AlertDialog(
              title: const Text('Create your family'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Start a new family tree. You will be the family admin.',
                      style: AppTheme.body(size: 13, color: AppTheme.muted),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _createName,
                      maxLength: 120,
                      enabled: !_createBusy,
                      decoration: const InputDecoration(
                        labelText: 'Family name',
                        hintText: 'e.g. Sharma Family',
                        counterText: '',
                      ),
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      key: ValueKey(_createGender),
                      initialValue: _createGender.isEmpty ? null : _createGender,
                      decoration: const InputDecoration(
                        labelText: 'Your gender (optional)',
                      ),
                      items: const [
                        DropdownMenuItem(value: 'male', child: Text('Male')),
                        DropdownMenuItem(value: 'female', child: Text('Female')),
                        DropdownMenuItem(value: 'other', child: Text('Other')),
                      ],
                      onChanged: _createBusy
                          ? null
                          : (v) => setDialog(() => _createGender = v ?? ''),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: _createBusy ? null : () => Navigator.pop(ctx, false),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: _createBusy
                      ? null
                      : () async {
                          final familyName = _createName.text.trim();
                          if (familyName.isEmpty) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Enter a family name')),
                            );
                            return;
                          }
                          setDialog(() => _createBusy = true);
                          try {
                            final res = await context
                                .read<FamilyApiService>()
                                .createMyFamily({
                              'familyName': familyName,
                              if (_createGender.isNotEmpty)
                                'gender': _createGender,
                            });
                            if (!ctx.mounted) return;
                            Navigator.pop(ctx, true);
                            if (!mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  (res.data is Map
                                          ? (res.data as Map)['message']
                                          : null)
                                      ?.toString() ??
                                      'Family created',
                                ),
                              ),
                            );
                          } catch (e) {
                            if (!mounted) return;
                            setDialog(() => _createBusy = false);
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('$e')),
                            );
                          }
                        },
                  child: Text(_createBusy ? 'Creating…' : 'Create family'),
                ),
              ],
            );
          },
        );
      },
    );
    if (created == true && mounted) {
      await _load();
      if (mounted) context.openShell('/family/tree');
    }
  }

  Future<void> _openJoinFamily() async {
    _familyQuery.clear();
    _joinMessage.clear();
    _familyResults = const [];
    _selectedJoinFamily = null;
    _searchBusy = false;
    _joinBusy = false;
    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialog) {
            Future<void> search() async {
              final q = _familyQuery.text.trim();
              if (q.length < 2) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Type at least 2 characters')),
                );
                return;
              }
              setDialog(() => _searchBusy = true);
              try {
                final res =
                    await context.read<FamilyApiService>().searchFamilies(q);
                final data = res.data is Map
                    ? Map<String, dynamic>.from(res.data as Map)
                    : <String, dynamic>{};
                final list = (data['families'] is List)
                    ? (data['families'] as List)
                        .whereType<Map>()
                        .map((e) => Map<String, dynamic>.from(e))
                        .toList()
                    : <Map<String, dynamic>>[];
                setDialog(() {
                  _familyResults = list;
                  _searchBusy = false;
                });
                if (list.isEmpty && mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('No families found')),
                  );
                }
              } catch (e) {
                setDialog(() => _searchBusy = false);
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('$e')),
                );
              }
            }

            Future<void> send() async {
              if (_selectedJoinFamily == null) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Select a family first')),
                );
                return;
              }
              final auth = context.read<AuthProvider>();
              final phone = normalizeLoginIdentifier(auth.user?.phone ?? '')
                  .replaceAll(RegExp(r'\D'), '');
              if (!RegExp(r'^[6-9]\d{9}$').hasMatch(phone)) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Add a valid mobile number on your profile before requesting to join.',
                    ),
                  ),
                );
                return;
              }
              setDialog(() => _joinBusy = true);
              try {
                final email = (auth.user?.email ?? '').trim();
                final res = await context
                    .read<FamilyApiService>()
                    .createFamilyJoinRequest(
                      fields: {
                        'familyId': _selectedJoinFamily!['id'],
                        'name': (auth.user?.name ?? 'Member').trim(),
                        'phone': phone,
                        if (email.isNotEmpty &&
                            !email.endsWith('@phone.familytree.local'))
                          'email': email,
                        if (_joinMessage.text.trim().isNotEmpty)
                          'message': _joinMessage.text.trim(),
                      },
                    );
                if (!ctx.mounted) return;
                Navigator.pop(ctx);
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      (res.data is Map
                              ? (res.data as Map)['message']
                              : null)
                          ?.toString() ??
                          'Join request sent',
                    ),
                  ),
                );
              } catch (e) {
                setDialog(() => _joinBusy = false);
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('$e')),
                );
              }
            }

            return AlertDialog(
              title: const Text('Join another family'),
              content: SizedBox(
                width: 420,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Search for a family and send a join request. An admin must approve it.',
                        style: AppTheme.body(size: 13, color: AppTheme.muted),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _familyQuery,
                              enabled: !_searchBusy && !_joinBusy,
                              decoration: const InputDecoration(
                                labelText: 'Search families',
                                hintText: 'Family name',
                              ),
                              onSubmitted: (_) => search(),
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton.filledTonal(
                            onPressed: _searchBusy || _joinBusy ? null : search,
                            icon: _searchBusy
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.search),
                          ),
                        ],
                      ),
                      if (_familyResults.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 160),
                          child: ListView.builder(
                            shrinkWrap: true,
                            itemCount: _familyResults.length,
                            itemBuilder: (_, i) {
                              final f = _familyResults[i];
                              final active = '${_selectedJoinFamily?['id']}' ==
                                  '${f['id']}';
                              return ListTile(
                                dense: true,
                                selected: active,
                                title: Text(f['name']?.toString() ?? 'Family'),
                                subtitle: (f['hometown'] ?? '')
                                        .toString()
                                        .trim()
                                        .isEmpty
                                    ? null
                                    : Text(f['hometown'].toString()),
                                onTap: _joinBusy
                                    ? null
                                    : () => setDialog(
                                          () => _selectedJoinFamily = f,
                                        ),
                              );
                            },
                          ),
                        ),
                      ],
                      const SizedBox(height: 10),
                      TextField(
                        controller: _joinMessage,
                        enabled: !_joinBusy,
                        maxLines: 2,
                        maxLength: 500,
                        decoration: const InputDecoration(
                          labelText: 'Message (optional)',
                          hintText: 'Say who you are or how you are related…',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: _joinBusy ? null : () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: _joinBusy || _selectedJoinFamily == null
                      ? null
                      : send,
                  child: Text(_joinBusy ? 'Sending…' : 'Send request'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _handleInvite(String id, {required bool accept}) async {
    if (_inviteBusyId != null) return;
    setState(() => _inviteBusyId = id);
    try {
      final api = context.read<FamilyApiService>();
      if (accept) {
        await api.acceptInvitation(id);
      } else {
        await api.rejectInvitation(id);
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(accept ? 'Invitation accepted' : 'Invitation rejected'),
        ),
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$e')),
      );
    } finally {
      if (mounted) setState(() => _inviteBusyId = null);
    }
  }

  int get _unreadNotices =>
      context.watch<FamilyNoticesUnreadProvider>().unreadCount;

  int get _unreadChats =>
      context.watch<FamilyChatUnreadProvider>().unreadCount;

  int get _notificationBadgeCount {
    var n = 0;
    for (final item in _notifications) {
      final read = item['is_read'] == true || item['isRead'] == true;
      if (!read) n += 1;
    }
    return n + _unreadNotices;
  }

  @override
  Widget build(BuildContext context) {
    context.watch<ThemeSettingsProvider>();
    final session = context.watch<FamilySessionProvider>();
    final auth = context.watch<AuthProvider>();
    final family = session.current;
    final wide = MediaQuery.sizeOf(context).width >= 840;
    final canOpenDrawer = !wide && Scaffold.maybeOf(context)?.hasDrawer == true;
    final meMember = _members.cast<FamilyMember?>().firstWhere(
          (m) => m?.userId == auth.user?.id,
          orElse: () => null,
        );
    // Prefer full display name (member profile / auth) — never clip to first token.
    final fullName = () {
      final fromMember = (meMember?.name ?? '').trim();
      if (fromMember.isNotEmpty) return fromMember;
      final fromAuth = (auth.user?.name ?? '').trim();
      if (fromAuth.isNotEmpty) return fromAuth;
      return 'there';
    }();
    final userAvatar = mediaUrl(
      meMember?.avatar ??
          _members
              .cast<FamilyMember?>()
              .firstWhere(
                (m) => _norm(m?.relationship) == 'sitecreator',
                orElse: () => null,
              )
              ?.avatar,
    );

    return Material(
      color: AppTheme.shellBg,
      child: Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: Opacity(
                opacity: AppTheme.isDark ? 0.08 : 0.16,
                child: Image.asset(
                  'assets/images/tree_canvas_bg.jpg',
                  fit: BoxFit.cover,
                  alignment: Alignment.topCenter,
                  errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                ),
              ),
            ),
          ),
          Column(
            children: [
              SafeArea(
                bottom: false,
                child: Padding(
                  padding:
                      EdgeInsets.fromLTRB(canOpenDrawer ? 2 : 14, 6, 8, 8),
                  child: Row(
                    children: [
                      if (canOpenDrawer)
                        IconButton(
                          tooltip: 'Menu',
                          onPressed: () => Scaffold.of(context).openDrawer(),
                          icon: Icon(Icons.menu_rounded, color: AppTheme.ink),
                        ),
                      const FtBrandMark(size: 38),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              family?.name ?? 'Family Tree',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTheme.display(
                                size: 22,
                                color: AppTheme.forestDark,
                              ),
                            ),
                            Text(
                              'Our Family • Our Roots • Forever ❤️',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTheme.body(
                                size: 11,
                                color: AppTheme.muted,
                                weight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Stack(
                        clipBehavior: Clip.none,
                        children: [
                          IconButton(
                            tooltip: 'Notifications',
                            onPressed: () async {
                              await context.push('/family/activity');
                              if (mounted) await _load();
                            },
                            icon: Icon(
                              Icons.notifications_outlined,
                              color: AppTheme.ink,
                            ),
                          ),
                          if (_notificationBadgeCount > 0)
                            Positioned(
                              right: 6,
                              top: 6,
                              child: FtCountBadge(
                                count: _notificationBadgeCount,
                                compact: true,
                              ),
                            ),
                        ],
                      ),
                      IconButton(
                        onPressed: _load,
                        icon: Icon(
                          Icons.refresh_rounded,
                          color: AppTheme.ink,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : RefreshIndicator(
                        onRefresh: _load,
                        child: ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: EdgeInsets.fromLTRB(
                            context.isWide ? 28 : 16,
                            4,
                            context.isWide ? 28 : 16,
                            100,
                          ),
                          children: [
                            if (_error != null)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: Text(
                                  _error!,
                                  style:
                                      AppTheme.body(color: Colors.red, size: 13),
                                ),
                              ),
                            _WelcomeHero(
                              userName: fullName,
                              polaroidUrl: userAvatar,
                              subtitle: family?.description?.trim().isNotEmpty ==
                                      true
                                  ? family!.description!.trim()
                                  : (!_loading && family == null)
                                      ? 'You are not in a family yet — create one or join another.'
                                      : '“Family is not an important thing, it’s everything.”',
                            ),
                            if (_invites.isNotEmpty) ...[
                              const SizedBox(height: 14),
                              _InvitesCard(
                                invites: _invites,
                                busyId: _inviteBusyId,
                                onAccept: (id) =>
                                    _handleInvite(id, accept: true),
                                onReject: (id) =>
                                    _handleInvite(id, accept: false),
                              ),
                            ],
                            if (!_loading && family == null) ...[
                              const SizedBox(height: 16),
                              _NoFamilyCard(
                                onCreate: _openCreateFamily,
                                onJoin: _openJoinFamily,
                              ),
                            ],
                            if (_loading || family != null) ...[
                              const SizedBox(height: 16),
                              _DashboardStatsRow(
                                loading: _loading,
                                members: _members.length,
                                generations: _generationCount,
                                photos: _photoCount,
                                upcomingEvents: _upcomingEventCount,
                              ),
                              const SizedBox(height: 16),
                              _QuickActionsGrid(
                                onTree: () => context.openShell('/family/tree'),
                                onFeed: () => context.openShell('/family/media'),
                                onChat: () => context.openShell('/family/chat'),
                                onEvents: () =>
                                    context.openShell('/family/events'),
                                onMap: () => context.openShell('/family/map'),
                                onProfile: () =>
                                    context.openShell('/family/profile'),
                                chatBadge: _unreadChats,
                              ),
                              if (_recentPosts.isNotEmpty) ...[
                                const SizedBox(height: 18),
                                _LatestFromFamily(
                                  posts: _recentPosts,
                                  onOpenFeed: () =>
                                      context.openShell('/family/media'),
                                ),
                              ],
                            ],
                          ],
                        ),
                      ),
              ),
            ],
          ),
          if (family != null)
            Positioned(
              right: 18,
              bottom: 18 + MediaQuery.paddingOf(context).bottom,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  FloatingActionButton(
                    heroTag: 'dashboard-chat-fab',
                    tooltip: 'Chat',
                    onPressed: () => context.openShell('/family/chat'),
                    backgroundColor: AppTheme.forest,
                    foregroundColor: Colors.white,
                    elevation: 6,
                    child: const Icon(Icons.chat_bubble_rounded),
                  ),
                  if (_unreadChats > 0)
                    Positioned(
                      right: -2,
                      top: -2,
                      child: FtCountBadge(count: _unreadChats, compact: true),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _NoFamilyCard extends StatelessWidget {
  const _NoFamilyCard({
    required this.onCreate,
    required this.onJoin,
  });

  final VoidCallback onCreate;
  final VoidCallback onJoin;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 20, 18, 18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFA7F3D0)),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFFECFDF5),
            Colors.white,
            Color(0xFFF0F9FF),
          ],
        ),
      ),
      child: Column(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: const Color(0xFFD1FAE5),
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Icon(Icons.park_rounded, color: Color(0xFF047857)),
          ),
          const SizedBox(height: 12),
          Text(
            'Start your family journey',
            style: AppTheme.display(size: 18),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 6),
          Text(
            'You were removed from a family, or you are not part of one yet. Create your own tree, or request to join another family.',
            style: AppTheme.body(size: 13, color: AppTheme.muted),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF047857),
                foregroundColor: Colors.white,
              ),
              onPressed: onCreate,
              icon: const Icon(Icons.park_rounded, size: 18),
              label: const Text('Create your family'),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF065F46),
                side: const BorderSide(color: Color(0xFF6EE7B7)),
              ),
              onPressed: onJoin,
              icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
              label: const Text('Join another family'),
            ),
          ),
        ],
      ),
    );
  }
}

class _WelcomeHero extends StatelessWidget {
  const _WelcomeHero({
    required this.userName,
    this.polaroidUrl,
    this.subtitle,
  });

  final String userName;
  final String? polaroidUrl;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      height: 132,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: const LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            Color(0xFF2F6B4F),
            Color(0xFF3D8B63),
            Color(0xFF4FA37A),
          ],
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF2F6B4F).withValues(alpha: 0.28),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned(
            left: -10,
            bottom: -16,
            child: Opacity(
              opacity: 0.35,
              child: Icon(
                Icons.park_rounded,
                size: 120,
                color: Colors.white.withValues(alpha: 0.9),
              ),
            ),
          ),
          Positioned(
            right: -20,
            top: -30,
            child: Container(
              width: 120,
              height: 120,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.08),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 14, 14),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        'Welcome back 👋',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTheme.body(
                          size: 13,
                          weight: FontWeight.w600,
                          color: Colors.white.withValues(alpha: 0.92),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        userName.isEmpty ? 'Family member' : userName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        softWrap: true,
                        style: AppTheme.display(
                          size: 20,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        subtitle ??
                            '“Family is not an important thing, it’s everything.”',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppTheme.body(
                          size: 12,
                          color: Colors.white.withValues(alpha: 0.92),
                        ).copyWith(fontStyle: FontStyle.italic),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Transform.rotate(
                  angle: 0.08,
                  child: Container(
                    width: 72,
                    height: 86,
                    padding: const EdgeInsets.fromLTRB(5, 5, 5, 14),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(8),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.2),
                          blurRadius: 10,
                          offset: const Offset(2, 4),
                        ),
                      ],
                    ),
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: polaroidUrl != null
                                ? Image.network(
                                    polaroidUrl!,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, __, ___) =>
                                        _polaroidFallback(),
                                  )
                                : _polaroidFallback(),
                          ),
                        ),
                        Positioned(
                          right: 2,
                          bottom: -2,
                          child: Icon(
                            Icons.favorite_rounded,
                            size: 14,
                            color: const Color(0xFFE11D48).withValues(alpha: 0.9),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _polaroidFallback() {
    return Container(
      color: const Color(0xFFE8F5E9),
      alignment: Alignment.center,
      child: Text(
        userName.isNotEmpty ? userName[0].toUpperCase() : '?',
        style: AppTheme.display(size: 28, color: AppTheme.forest),
      ),
    );
  }
}

class _QuickActionsGrid extends StatelessWidget {
  const _QuickActionsGrid({
    required this.onTree,
    required this.onFeed,
    required this.onChat,
    required this.onEvents,
    required this.onMap,
    required this.onProfile,
    this.chatBadge = 0,
  });

  final VoidCallback onTree;
  final VoidCallback onFeed;
  final VoidCallback onChat;
  final VoidCallback onEvents;
  final VoidCallback onMap;
  final VoidCallback onProfile;
  final int chatBadge;

  @override
  Widget build(BuildContext context) {
    final items = <(IconData, String, Color, Color, VoidCallback, int)>[
      (
        Icons.account_tree_rounded,
        'Tree',
        const Color(0xFFE8F5E9),
        const Color(0xFF2E7D32),
        onTree,
        0,
      ),
      (
        Icons.auto_awesome_mosaic_rounded,
        'Feed',
        const Color(0xFFE3F2FD),
        const Color(0xFF1565C0),
        onFeed,
        0,
      ),
      (
        Icons.chat_bubble_rounded,
        'Chat',
        const Color(0xFFFCE4EC),
        const Color(0xFFC2185B),
        onChat,
        chatBadge,
      ),
      (
        Icons.event_rounded,
        'Events',
        const Color(0xFFFFF3E0),
        const Color(0xFFEF6C00),
        onEvents,
        0,
      ),
      (
        Icons.map_rounded,
        'Map',
        const Color(0xFFF3E5F5),
        const Color(0xFF7B1FA2),
        onMap,
        0,
      ),
      (
        Icons.person_rounded,
        'Profile',
        const Color(0xFFE0F2F1),
        const Color(0xFF00796B),
        onProfile,
        0,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 10.0;
        final w = (constraints.maxWidth - gap) / 2;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final item in items)
              SizedBox(
                width: w,
                child: _QuickActionTile(
                  icon: item.$1,
                  label: item.$2,
                  soft: item.$3,
                  accent: item.$4,
                  onTap: item.$5,
                  badge: item.$6,
                ),
              ),
          ],
        );
      },
    );
  }
}

class _QuickActionTile extends StatelessWidget {
  const _QuickActionTile({
    required this.icon,
    required this.label,
    required this.soft,
    required this.accent,
    required this.onTap,
    this.badge = 0,
  });

  final IconData icon;
  final String label;
  final Color soft;
  final Color accent;
  final VoidCallback onTap;
  final int badge;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Ink(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
          decoration: BoxDecoration(
            color: AppTheme.card,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppTheme.borderSoft),
            boxShadow: [
              BoxShadow(
                color: accent.withValues(alpha: 0.08),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: soft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: accent, size: 22),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  style: AppTheme.body(weight: FontWeight.w800, size: 14),
                ),
              ),
              if (badge > 0) ...[
                FtCountBadge(count: badge),
                const SizedBox(width: 4),
              ],
              Icon(Icons.chevron_right_rounded, color: AppTheme.muted),
            ],
          ),
        ),
      ),
    );
  }
}

class _LatestFromFamily extends StatelessWidget {
  const _LatestFromFamily({
    required this.posts,
    required this.onOpenFeed,
  });

  final List<Map<String, dynamic>> posts;
  final VoidCallback onOpenFeed;

  String? _url(Map<String, dynamic> item) => mediaUrl(
        (item['url'] ??
                item['image'] ??
                item['path'] ??
                item['file_path'] ??
                item['filePath'])
            ?.toString(),
      );

  String _title(Map<String, dynamic> item) {
    final caption = (item['caption'] ?? '').toString().trim();
    if (caption.isNotEmpty) return caption;
    final user = item['user'] is Map
        ? Map<String, dynamic>.from(item['user'] as Map)
        : null;
    final author = (item['authorName'] ??
            item['uploadedByName'] ??
            user?['name'] ??
            'Family')
        .toString();
    return '$author shared a moment';
  }

  String _date(Map<String, dynamic> item) {
    final raw =
        item['createdAt'] ?? item['created_at'] ?? item['uploadedAt'];
    final when = DateTime.tryParse('$raw');
    if (when == null) return '';
    return DateFormat.MMMd().add_y().format(when.toLocal());
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Latest from family',
                style: AppTheme.body(weight: FontWeight.w800, size: 15),
              ),
            ),
            TextButton(
              onPressed: onOpenFeed,
              child: Text(
                'See all →',
                style: AppTheme.body(
                  weight: FontWeight.w700,
                  color: AppTheme.forest,
                  size: 13,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 148,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: posts.length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (_, i) {
              final post = posts[i];
              final url = _url(post);
              return InkWell(
                onTap: onOpenFeed,
                borderRadius: BorderRadius.circular(18),
                child: Container(
                  width: 190,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.08),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (url != null)
                        Image.network(
                          url,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => Container(
                            color: AppTheme.cream,
                          ),
                        )
                      else
                        Container(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [
                                AppTheme.forest,
                                AppTheme.emerald600,
                              ],
                            ),
                          ),
                        ),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.transparent,
                              Colors.black.withValues(alpha: 0.72),
                            ],
                          ),
                        ),
                      ),
                      Positioned(
                        left: 12,
                        right: 12,
                        bottom: 12,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _title(post),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: AppTheme.body(
                                size: 13,
                                weight: FontWeight.w800,
                                color: Colors.white,
                              ),
                            ),
                            if (_date(post).isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                _date(post),
                                style: AppTheme.body(
                                  size: 11,
                                  color: Colors.white70,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _DashboardStatsRow extends StatelessWidget {
  const _DashboardStatsRow({
    required this.loading,
    required this.members,
    required this.generations,
    required this.photos,
    required this.upcomingEvents,
  });

  final bool loading;
  final int members;
  final int generations;
  final int photos;
  final int upcomingEvents;

  @override
  Widget build(BuildContext context) {
    final items = [
      (Icons.groups_rounded, members, 'Members', const Color(0xFF059669)),
      (Icons.account_tree_rounded, generations, 'Generations',
          const Color(0xFF7C3AED)),
      (Icons.photo_library_outlined, photos, 'Photos', const Color(0xFF0284C7)),
      (Icons.event_available_rounded, upcomingEvents, 'Events',
          const Color(0xFFEA580C)),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 640;
        final children = [
          for (final item in items)
            _StatChip(
              icon: item.$1,
              value: loading ? '—' : '${item.$2}',
              label: item.$3,
              accent: item.$4,
            ),
        ];
        if (wide) {
          return Row(
            children: [
              for (var i = 0; i < children.length; i++) ...[
                if (i > 0) const SizedBox(width: 10),
                Expanded(child: children[i]),
              ],
            ],
          );
        }
        return Column(
          children: [
            Row(
              children: [
                Expanded(child: children[0]),
                const SizedBox(width: 10),
                Expanded(child: children[1]),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(child: children[2]),
                const SizedBox(width: 10),
                Expanded(child: children[3]),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _StatChip extends StatelessWidget {
  const _StatChip({
    required this.icon,
    required this.value,
    required this.label,
    required this.accent,
  });

  final IconData icon;
  final String value;
  final String label;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      decoration: BoxDecoration(
        color: AppTheme.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.borderSoft),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 18, color: accent),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  style: AppTheme.body(weight: FontWeight.w800, size: 16),
                ),
                Text(
                  label,
                  style: AppTheme.body(size: 11, color: AppTheme.muted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _InvitesCard extends StatelessWidget {
  const _InvitesCard({
    required this.invites,
    required this.onAccept,
    required this.onReject,
    this.busyId,
  });

  final List<Map<String, dynamic>> invites;
  final Future<void> Function(String id) onAccept;
  final Future<void> Function(String id) onReject;
  final String? busyId;

  @override
  Widget build(BuildContext context) {
    return FtSectionCard(
      color: AppTheme.amber50,
      borderColor: AppTheme.amber200,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Invitations for you',
            style: AppTheme.body(weight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          ...invites.map((inv) {
            final id = (inv['id'] ?? '').toString();
            final busy = busyId == id;
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.card,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppTheme.amber200),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${inv['invitedBy'] ?? 'A family admin'} invited you to ${inv['familyName'] ?? 'a family'} as ${inv['relationship'] ?? 'member'}',
                      style: AppTheme.body(size: 13),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        FilledButton(
                          onPressed: busy || busyId != null
                              ? null
                              : () => onAccept(id),
                          child: busy
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Text('Accept'),
                        ),
                        OutlinedButton(
                          onPressed: busy || busyId != null
                              ? null
                              : () => onReject(id),
                          child: const Text('Reject'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          }),
        ],
      ),
    );
  }
}
