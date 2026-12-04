import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../app/theme.dart';
import '../../../../core/utils/media_url.dart';
import '../../../../core/widgets/speech_to_text_button.dart';
import '../../data/family_api_service.dart';
import '../../data/models/family_models.dart';
import 'family_chat_live.dart';

/// Family private rooms — list, create, invite, chat (web Media parity).
class FamilyRoomPanel extends StatefulWidget {
  const FamilyRoomPanel({
    super.key,
    required this.familyId,
    this.members = const [],
    this.myUserId,
    this.onRoomOpenChanged,
  });

  final String familyId;
  final List<FamilyMember> members;
  final String? myUserId;
  final ValueChanged<bool>? onRoomOpenChanged;

  @override
  State<FamilyRoomPanel> createState() => FamilyRoomPanelState();
}

class FamilyRoomPanelState extends State<FamilyRoomPanel> {
  List<Map<String, dynamic>> _rooms = const [];
  List<Map<String, dynamic>> _invites = const [];
  Map<String, dynamic>? _openRoom;
  List<Map<String, dynamic>> _roomMembers = const [];
  List<Map<String, dynamic>> _roomMessages = const [];
  final _draft = TextEditingController();
  final _scroll = ScrollController();
  bool _loading = true;
  bool _roomLoading = false;
  bool _sending = false;
  List<String> _invitePick = const [];
  FamilyChatLivePoller? _live;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _ensureLivePoller();
      loadRooms();
    });
  }

  void _ensureLivePoller() {
    if (!mounted) return;
    _live?.stop();
    final api = context.read<FamilyApiService>();
    _live = FamilyChatLivePoller(api: api, familyId: widget.familyId)
      ..onRoomMessages = (merge) {
        if (!mounted || _openRoom == null) return;
        setState(() => _roomMessages = merge(_roomMessages));
      }
      ..roomId = (_openRoom?['id'] ?? '').toString().isEmpty
          ? null
          : (_openRoom?['id'] ?? '').toString()
      ..start();
  }

  @override
  void didUpdateWidget(covariant FamilyRoomPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.familyId != widget.familyId) {
      closeRoom();
      _ensureLivePoller();
      loadRooms();
    }
  }

  @override
  void dispose() {
    _live?.stop();
    _draft.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> loadRooms() async {
    setState(() => _loading = true);
    try {
      final res =
          await context.read<FamilyApiService>().listFamilyRooms(widget.familyId);
      final data = res.data;
      List rooms = const [];
      List invites = const [];
      if (data is Map) {
        if (data['rooms'] is List) rooms = data['rooms'] as List;
        if (data['invites'] is List) invites = data['invites'] as List;
      }
      _rooms = rooms
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      _invites = invites
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    } catch (e) {
      _rooms = const [];
      _invites = const [];
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not load rooms: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _notifyRoomOpen(bool open) {
    final cb = widget.onRoomOpenChanged;
    if (cb == null) return;
    // Defer parent setState so we never notify during build/dispose.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      cb(open);
    });
  }

  void closeRoom() {
    if (!mounted) return;
    setState(() {
      _openRoom = null;
      _roomMembers = const [];
      _roomMessages = const [];
      _draft.clear();
      _invitePick = const [];
    });
    _live?.roomId = null;
    _notifyRoomOpen(false);
  }

  Future<void> openRoom(String roomId) async {
    if (!mounted) return;
    setState(() {
      _roomLoading = true;
      _openRoom = {'id': roomId, 'name': 'Room'};
      _invitePick = const [];
    });
    _notifyRoomOpen(true);
    _live?.roomId = roomId;
    try {
      final res = await context
          .read<FamilyApiService>()
          .listFamilyRoomMessages(widget.familyId, roomId);
      final data = res.data is Map
          ? Map<String, dynamic>.from(res.data as Map)
          : <String, dynamic>{};
      _openRoom = data['room'] is Map
          ? Map<String, dynamic>.from(data['room'] as Map)
          : {'id': roomId, 'name': 'Room'};
      _roomMembers = (data['members'] is List ? data['members'] as List : [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      _roomMessages = (data['messages'] is List ? data['messages'] as List : [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      _scrollToEnd();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      closeRoom();
    } finally {
      if (mounted) setState(() => _roomLoading = false);
    }
  }

  Future<void> _send() async {
    final body = _draft.text.trim();
    final roomId = (_openRoom?['id'] ?? '').toString();
    if (body.isEmpty || roomId.isEmpty) return;
    setState(() => _sending = true);
    _live?.pause = true;
    try {
      final res = await context
          .read<FamilyApiService>()
          .sendFamilyRoomMessage(widget.familyId, roomId, body);
      final data = res.data;
      Map<String, dynamic>? msg;
      if (data is Map && data['message'] is Map) {
        msg = Map<String, dynamic>.from(data['message'] as Map);
      }
      if (msg != null) {
        setState(() {
          _roomMessages = [..._roomMessages, msg!];
          _draft.clear();
        });
        _scrollToEnd();
      }
      loadRooms();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      _live?.pause = false;
      if (mounted) setState(() => _sending = false);
    }
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent + 80,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    });
  }

  List<FamilyMember> get _accountMembers => widget.members
      .where(
        (m) =>
            m.userId != null &&
            m.userId!.isNotEmpty &&
            m.isAlive &&
            m.userId != widget.myUserId,
      )
      .toList();

  /// Room APIs often return relative upload paths — resolve like chat avatars.
  String? _roomMemberAvatarUrl(Map<String, dynamic> m) {
    final user = m['user'] is Map
        ? Map<String, dynamic>.from(m['user'] as Map)
        : null;
    final profile = m['profile_info'] ?? m['profileInfo'];
    final profileMap =
        profile is Map ? Map<String, dynamic>.from(profile) : null;
    final raw = (m['avatar'] ??
            m['profileImage'] ??
            user?['avatar'] ??
            profileMap?['avatar'] ??
            profileMap?['profileImage'])
        ?.toString();
    var url = mediaUrl(raw);
    if (url != null) return url;

    final uid = (m['userId'] ?? m['user_id'] ?? '').toString();
    if (uid.isEmpty) return null;
    for (final fm in widget.members) {
      if (fm.userId == uid) return mediaUrl(fm.avatar);
    }
    return null;
  }

  /// Web-parity create-room sheet (name + description + invitees).
  Future<void> createRoom() async {
    if (!mounted) return;
    if (_openRoom != null) closeRoom();

    final payload = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: AppTheme.canvas,
      builder: (ctx) => _CreateRoomSheet(members: _accountMembers),
    );
    if (!mounted || payload == null) return;

    final name = (payload['name'] ?? '').toString().trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Room name is required.')),
      );
      return;
    }

    try {
      final res = await context.read<FamilyApiService>().createFamilyRoom(
            widget.familyId,
            {
              'name': name,
              'description': (payload['description'] ?? '').toString().trim(),
              'userIds': payload['userIds'] is List
                  ? List<String>.from(
                      (payload['userIds'] as List).map((e) => e.toString()),
                    )
                  : const <String>[],
            },
          );
      if (!mounted) return;
      await loadRooms();
      if (!mounted) return;
      final data = res.data;
      String? roomId;
      if (data is Map) {
        if (data['room'] is Map) {
          roomId = data['room']['id']?.toString();
        }
        roomId ??= data['id']?.toString();
      }
      if (roomId != null && roomId.isNotEmpty) {
        await openRoom(roomId);
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Room created. People join after they accept.'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not create room: $e')),
      );
    }
  }

  Future<void> _respondInvite(String roomId, bool accept) async {
    try {
      await context
          .read<FamilyApiService>()
          .respondFamilyRoomInvite(widget.familyId, roomId, accept);
      await loadRooms();
      if (accept) openRoom(roomId);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(accept ? 'You joined the room' : 'Request declined'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  String _memberStatusLabel(Map<String, dynamic> m) {
    if (m['isOwner'] == true) return 'Owner';
    final status = (m['status'] ?? '').toString().toLowerCase();
    if (status == 'pending') return 'Pending';
    if (status == 'declined') return 'Declined';
    if (status == 'joined') return 'Joined';
    return status.isEmpty ? 'Member' : status;
  }

  Color _memberStatusColor(Map<String, dynamic> m) {
    if (m['isOwner'] == true) return const Color(0xFF6D28D9);
    final status = (m['status'] ?? '').toString().toLowerCase();
    if (status == 'pending') return const Color(0xFFB45309);
    if (status == 'declined') return const Color(0xFFE11D48);
    return AppTheme.forest;
  }

  Future<void> _showRoomMembers() async {
    final members = List<Map<String, dynamic>>.from(_roomMembers);
    members.sort((a, b) {
      final aOwner = a['isOwner'] == true ? 0 : 1;
      final bOwner = b['isOwner'] == true ? 0 : 1;
      if (aOwner != bOwner) return aOwner - bOwner;
      final aPending =
          (a['status'] ?? '').toString().toLowerCase() == 'pending' ? 1 : 0;
      final bPending =
          (b['status'] ?? '').toString().toLowerCase() == 'pending' ? 1 : 0;
      if (aPending != bPending) return aPending - bPending;
      return (a['name'] ?? '')
          .toString()
          .toLowerCase()
          .compareTo((b['name'] ?? '').toString().toLowerCase());
    });

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: AppTheme.canvas,
      builder: (ctx) {
        final maxH = MediaQuery.sizeOf(ctx).height * 0.7;
        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxH),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Room members',
                  style: AppTheme.display(size: 20),
                ),
                const SizedBox(height: 4),
                Text(
                  members.isEmpty
                      ? 'No members to show yet'
                      : '${members.length} in this room',
                  style: AppTheme.body(size: 12, color: AppTheme.muted),
                ),
                const SizedBox(height: 12),
                if (members.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      'Invite family to join this room.',
                      style: AppTheme.body(color: AppTheme.muted),
                    ),
                  )
                else
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: members.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (_, i) {
                        final m = members[i];
                        final name = (m['name'] ?? 'Member').toString();
                        final avatar = _roomMemberAvatarUrl(m);
                        final statusLabel = _memberStatusLabel(m);
                        final statusColor = _memberStatusColor(m);
                        final initial = name.trim().isNotEmpty
                            ? name.trim()[0].toUpperCase()
                            : '?';
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: CircleAvatar(
                            radius: 20,
                            backgroundColor: AppTheme.softFill,
                            backgroundImage: avatar != null
                                ? NetworkImage(avatar)
                                : null,
                            child: avatar == null
                                ? Text(
                                    initial,
                                    style: AppTheme.body(
                                      weight: FontWeight.w700,
                                      color: AppTheme.ink,
                                    ),
                                  )
                                : null,
                          ),
                          title: Text(
                            name,
                            style: AppTheme.body(weight: FontWeight.w700),
                          ),
                          trailing: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: statusColor.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              statusLabel,
                              style: AppTheme.body(
                                size: 11,
                                weight: FontWeight.w700,
                                color: statusColor,
                              ),
                            ),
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

  Future<void> _inviteMembers() async {
    final roomId = (_openRoom?['id'] ?? '').toString();
    if (roomId.isEmpty) return;
    final existing = _roomMembers
        .map((m) => (m['userId'] ?? m['user_id'] ?? '').toString())
        .where((id) => id.isNotEmpty)
        .toSet();
    final candidates =
        _accountMembers.where((m) => !existing.contains(m.userId)).toList();
    var picked = <String>{..._invitePick};
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: AppTheme.canvas,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => Padding(
          padding: EdgeInsets.only(
            left: 16,
            right: 16,
            bottom: MediaQuery.viewInsetsOf(ctx).bottom + 16,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Invite to room', style: AppTheme.display(size: 20)),
              const SizedBox(height: 8),
              if (candidates.isEmpty)
                Text(
                  'Everyone is already in this room.',
                  style: AppTheme.body(color: AppTheme.muted),
                )
              else
                ...candidates.map(
                  (m) => CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: picked.contains(m.userId),
                    title: Text(m.name),
                    onChanged: (v) {
                      setLocal(() {
                        final next = {...picked};
                        if (v == true) {
                          next.add(m.userId!);
                        } else {
                          next.remove(m.userId);
                        }
                        picked = next;
                      });
                    },
                  ),
                ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: candidates.isEmpty
                      ? null
                      : () => Navigator.pop(ctx, true),
                  child: const Text('Send invites'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (ok != true || picked.isEmpty || !mounted) return;
    try {
      await context.read<FamilyApiService>().inviteFamilyRoomMembers(
            widget.familyId,
            roomId,
            picked.toList(),
          );
      setState(() => _invitePick = const []);
      await openRoom(roomId);
      loadRooms();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Join request sent')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _leaveRoom() async {
    final roomId = (_openRoom?['id'] ?? '').toString();
    if (roomId.isEmpty) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Leave this room?'),
        content: const Text('You will stop seeing its chat.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Leave'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    try {
      await context
          .read<FamilyApiService>()
          .leaveFamilyRoom(widget.familyId, roomId);
      closeRoom();
      await loadRooms();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_openRoom != null) return _buildRoomChat();
    return _buildList();
  }

  Widget _buildList() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 88),
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
          decoration: BoxDecoration(
            color: AppTheme.card,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppTheme.borderSoft),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Rooms',
                  style: AppTheme.body(
                    size: 15,
                    weight: FontWeight.w800,
                  ),
                ),
              ),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: AppTheme.accentPink,
                  foregroundColor: Colors.white,
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  minimumSize: const Size(0, 34),
                ),
                onPressed: createRoom,
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Create'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        if (_invites.isEmpty && _rooms.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 16, 8, 8),
            child: Column(
              children: [
                Text(
                  'Create a room, name it, and add family. Only people you add can see it, and they join after they accept.',
                  textAlign: TextAlign.center,
                  style: AppTheme.body(size: 12, color: AppTheme.muted),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppTheme.accentPink,
                      foregroundColor: Colors.white,
                      minimumSize: const Size.fromHeight(44),
                    ),
                    onPressed: createRoom,
                    icon: const Icon(Icons.add_home_outlined),
                    label: const Text('Create room'),
                  ),
                ),
              ],
            ),
          ),
        ..._invites.map((invite) {
          final id = (invite['id'] ?? '').toString();
          return Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppTheme.amber50,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppTheme.amber200),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  invite['name']?.toString() ?? 'Room invite',
                  style: AppTheme.body(weight: FontWeight.w800),
                ),
                Text(
                  '${invite['invitedByName'] ?? 'Someone'} invited you'
                  '${(invite['description'] ?? '').toString().isNotEmpty ? ' · ${invite['description']}' : ''}',
                  style: AppTheme.body(size: 11, color: AppTheme.muted),
                ),
                Row(
                  children: [
                    TextButton(
                      onPressed: () => _respondInvite(id, true),
                      child: const Text('Accept'),
                    ),
                    TextButton(
                      onPressed: () => _respondInvite(id, false),
                      child: const Text('Decline'),
                    ),
                  ],
                ),
              ],
            ),
          );
        }),
        ..._rooms.map((room) {
          final id = (room['id'] ?? '').toString();
          final last = room['lastMessage'] is Map
              ? (room['lastMessage']['body'] ?? '').toString()
              : (room['description'] ??
                      '${room['memberCount'] ?? ''} in this room')
                  .toString();
          final name = (room['name'] ?? 'Room').toString();
          return Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              onTap: () => openRoom(id),
              leading: CircleAvatar(
                backgroundColor: const Color(0xFFEDE9FE),
                child: Text(
                  name.isNotEmpty ? name[0].toUpperCase() : 'R',
                  style: const TextStyle(
                    color: Color(0xFF6D28D9),
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              title: Row(
                children: [
                  Flexible(
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.body(weight: FontWeight.w700),
                    ),
                  ),
                  if (room['isOwner'] == true) ...[
                    const SizedBox(width: 6),
                    Text(
                      'Owner',
                      style: AppTheme.body(
                        size: 10,
                        color: const Color(0xFF6D28D9),
                      ),
                    ),
                  ],
                ],
              ),
              subtitle: Text(
                last,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: const Icon(Icons.group_outlined, size: 18),
            ),
          );
        }),
      ],
    );
  }

  Widget _buildRoomChat() {
    final name = (_openRoom?['name'] ?? 'Room').toString();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 4),
          child: Row(
            children: [
              IconButton(
                onPressed: closeRoom,
                icon: const Icon(Icons.arrow_back),
              ),
              Expanded(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.body(weight: FontWeight.w800),
                ),
              ),
              IconButton(
                tooltip: 'Members',
                onPressed: _showRoomMembers,
                icon: const Icon(Icons.groups_outlined),
              ),
              IconButton(
                tooltip: 'Invite',
                onPressed: _inviteMembers,
                icon: const Icon(Icons.person_add_alt_1_outlined),
              ),
              IconButton(
                tooltip: 'Leave',
                onPressed: _leaveRoom,
                icon: const Icon(Icons.logout),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: _roomLoading
              ? const Center(child: CircularProgressIndicator())
              : _roomMessages.isEmpty
                  ? Center(
                      child: Text(
                        'No messages yet',
                        style: AppTheme.body(size: 12, color: AppTheme.muted),
                      ),
                    )
                  : ListView.builder(
                      controller: _scroll,
                      padding: const EdgeInsets.all(12),
                      itemCount: _roomMessages.length,
                      itemBuilder: (_, i) {
                        final m = _roomMessages[i];
                        final fromMe = m['fromMe'] == true ||
                            m['from_me'] == true ||
                            (widget.myUserId != null &&
                                (m['senderId'] ?? m['userId'] ?? '')
                                        .toString() ==
                                    widget.myUserId);
                        final body =
                            (m['body'] ?? m['message'] ?? '').toString();
                        final sender =
                            (m['senderName'] ?? m['name'] ?? '').toString();
                        return Align(
                          alignment: fromMe
                              ? Alignment.centerRight
                              : Alignment.centerLeft,
                          child: Container(
                            margin: const EdgeInsets.only(bottom: 6),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            constraints: BoxConstraints(
                              maxWidth:
                                  MediaQuery.sizeOf(context).width * 0.75,
                            ),
                            decoration: BoxDecoration(
                              color: fromMe
                                  ? AppTheme.accentPink
                                  : AppTheme.card,
                              borderRadius: BorderRadius.circular(14),
                              border: fromMe
                                  ? null
                                  : Border.all(color: AppTheme.borderSoft),
                            ),
                            child: Column(
                              crossAxisAlignment: fromMe
                                  ? CrossAxisAlignment.end
                                  : CrossAxisAlignment.start,
                              children: [
                                if (!fromMe && sender.isNotEmpty)
                                  Text(
                                    sender,
                                    style: AppTheme.body(
                                      size: 10,
                                      weight: FontWeight.w700,
                                      color: AppTheme.muted,
                                    ),
                                  ),
                                Text(
                                  body,
                                  style: AppTheme.body(
                                    size: 12,
                                    color:
                                        fromMe ? Colors.white : AppTheme.ink,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
        ),
        SafeArea(
          top: false,
          minimum: const EdgeInsets.only(bottom: 8),
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              8,
              6,
              8,
              8 + MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: Row(
              children: [
                SpeechToTextButton(
                  onResult: (text) {
                    final cur = _draft.text.trim();
                    _draft.text = cur.isEmpty ? text : '$cur $text';
                    _draft.selection = TextSelection.collapsed(
                      offset: _draft.text.length,
                    );
                    setState(() {});
                  },
                ),
                Expanded(
                  child: TextField(
                    controller: _draft,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _send(),
                    decoration: InputDecoration(
                      hintText: 'Message room…',
                      isDense: true,
                      filled: true,
                      fillColor: AppTheme.tabTrack,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(999),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                IconButton.filled(
                  style: IconButton.styleFrom(
                    backgroundColor: AppTheme.accentPink,
                    foregroundColor: Colors.black,
                  ),
                  onPressed: _sending ? null : _send,
                  icon: const Icon(Icons.send, size: 18),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Owns its text controllers so dispose is safe when the sheet closes/back.
class _CreateRoomSheet extends StatefulWidget {
  const _CreateRoomSheet({required this.members});

  final List<FamilyMember> members;

  @override
  State<_CreateRoomSheet> createState() => _CreateRoomSheetState();
}

class _CreateRoomSheetState extends State<_CreateRoomSheet> {
  late final TextEditingController _name;
  late final TextEditingController _description;
  final Set<String> _picked = <String>{};
  bool _nameError = false;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController();
    _description = TextEditingController();
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  bool get _allSelected {
    if (widget.members.isEmpty) return false;
    return widget.members.every((m) => _picked.contains(m.userId));
  }

  void _toggleSelectAll() {
    setState(() {
      if (_allSelected) {
        _picked.clear();
      } else {
        for (final m in widget.members) {
          final id = m.userId;
          if (id != null) _picked.add(id);
        }
      }
    });
  }

  void _submit() {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _nameError = true);
      return;
    }
    Navigator.of(context).pop(<String, dynamic>{
      'name': name,
      'description': _description.text.trim(),
      'userIds': _picked.toList(),
    });
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        bottom: MediaQuery.viewInsetsOf(context).bottom + 16,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Create a room',
                    style: AppTheme.display(size: 20),
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close, size: 20),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _name,
              textInputAction: TextInputAction.next,
              autofocus: true,
              decoration: InputDecoration(
                labelText: 'Room name',
                hintText: 'Room name',
                errorText: _nameError ? 'Room name is required' : null,
              ),
              onChanged: (_) {
                if (_nameError) setState(() => _nameError = false);
              },
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _description,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'What is this room for?',
                hintText: 'Description (optional)',
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Add family — they join after they accept',
                    style: AppTheme.body(
                      size: 12,
                      weight: FontWeight.w700,
                      color: AppTheme.muted,
                    ),
                  ),
                ),
                if (widget.members.isNotEmpty)
                  TextButton(
                    onPressed: _toggleSelectAll,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      foregroundColor: AppTheme.accentPink,
                    ),
                    child: Text(
                      _allSelected ? 'Deselect all' : 'Select all',
                      style: AppTheme.body(
                        size: 12,
                        weight: FontWeight.w700,
                        color: AppTheme.accentPink,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            if (widget.members.isEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  'No other family accounts to add yet. You can still create the room.',
                  style: AppTheme.body(size: 12, color: AppTheme.muted),
                ),
              )
            else
              ...widget.members.map(
                (m) {
                  final id = m.userId!;
                  return CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: _picked.contains(id),
                    title: Text(m.name),
                    subtitle: Text(m.relationship ?? ''),
                    onChanged: (v) {
                      setState(() {
                        if (v == true) {
                          _picked.add(id);
                        } else {
                          _picked.remove(id);
                        }
                      });
                    },
                  );
                },
              ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppTheme.accentPink,
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(44),
                ),
                onPressed: _submit,
                child: const Text('Create room'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
