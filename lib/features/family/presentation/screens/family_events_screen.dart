import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../../../app/theme.dart';
import '../../../../core/mixins/family_id_reload_mixin.dart';
import '../../../../core/widgets/ft_branded_page.dart';
import '../../../../core/widgets/responsive.dart';
import '../../../auth/presentation/providers/auth_providers.dart';
import '../../data/family_api_service.dart';
import '../../data/models/family_models.dart';
import '../providers/family_providers.dart';

const _kinds = ['birthday', 'anniversary', 'event'];

String _wishDraft(Map<String, dynamic> event) {
  final name = (event['memberName'] ?? 'there').toString();
  final kind = (event['kind'] ?? event['type'] ?? 'event').toString().toLowerCase();
  if (kind == 'birthday') return 'Happy birthday, $name!';
  if (kind == 'anniversary') return 'Happy anniversary, $name!';
  final title = (event['title'] ?? 'this event').toString();
  return 'Thinking of you — $title';
}

class FamilyEventsScreen extends StatefulWidget {
  const FamilyEventsScreen({super.key});

  @override
  State<FamilyEventsScreen> createState() => _FamilyEventsScreenState();
}

class _FamilyEventsScreenState extends State<FamilyEventsScreen>
    with FamilyIdReloadMixin {
  List<Map<String, dynamic>> _events = const [];
  List<FamilyMember> _members = const [];
  bool _loading = true;
  bool _canAdd = true;
  bool _isAdmin = false;
  String? _myMemberId;
  String? _error;
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  DateTime? _selectedDay;

  bool _canManage(Map<String, dynamic> event) => event['canManage'] == true;

  List<FamilyMember> get _memberChoices {
    // Active membership only (living + memorial). Hide inactive / removed.
    final eligible = _members.where((m) => m.isActiveMembership).toList();
    if (_isAdmin) return eligible;
    final me = _myMemberId;
    if (me == null || me.isEmpty) return const [];
    return eligible.where((m) => m.id == me).toList();
  }

  @override
  void initState() {
    super.initState();
    _selectedDay = DateTime.now();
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

  DateTime? _eventDate(Map<String, dynamic> e) {
    final raw = e['eventDate'] ?? e['event_date'] ?? e['date'];
    if (raw == null) return null;
    return DateTime.tryParse(raw.toString());
  }

  String _kind(Map<String, dynamic> e) =>
      (e['kind'] ?? e['type'] ?? 'event').toString().toLowerCase();

  List<Map<String, dynamic>> get _forSelected {
    final day = _selectedDay;
    if (day == null) return const [];
    return _events.where((e) {
      final d = _eventDate(e);
      if (d == null) return false;
      return d.month == day.month && d.day == day.day;
    }).toList();
  }

  List<Map<String, dynamic>> get _upcoming {
    final now = DateTime.now();
    final ranked = [..._events]..sort((a, b) {
        final da = _eventDate(a);
        final db = _eventDate(b);
        if (da == null && db == null) return 0;
        if (da == null) return 1;
        if (db == null) return -1;
        final na = DateTime(now.year, da.month, da.day);
        final nb = DateTime(now.year, db.month, db.day);
        final aa = na.isBefore(DateTime(now.year, now.month, now.day))
            ? DateTime(now.year + 1, da.month, da.day)
            : na;
        final bb = nb.isBefore(DateTime(now.year, now.month, now.day))
            ? DateTime(now.year + 1, db.month, db.day)
            : nb;
        return aa.compareTo(bb);
      });
    return ranked.take(6).toList();
  }

  Future<void> _load() async {
    final session = context.read<FamilySessionProvider>();
    if (session.familyId == null) await session.loadMine();
    if (!mounted) return;
    final familyId = session.familyId;
    if (familyId == null) {
      setState(() {
        _loading = false;
        _error = 'No family';
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final api = context.read<FamilyApiService>();
      final results = await Future.wait([
        api.listFamilyEvents(familyId),
        api.listFamilyMembers(familyId),
      ]);
      final data = results[0].data;
      List list = const [];
      var canAdd = true;
      var isAdmin = false;
      if (data is Map) {
        if (data['events'] is List) list = data['events'] as List;
        if (data['canAdd'] == false) canAdd = false;
        isAdmin = data['isAdmin'] == true;
      } else if (data is List) {
        list = data;
      }
      final mdata = results[1].data;
      List mlist = const [];
      if (mdata is Map && mdata['members'] is List) {
        mlist = mdata['members'] as List;
      } else if (mdata is List) {
        mlist = mdata;
      }
      final members = mlist
          .whereType<Map>()
          .map((e) => FamilyMember.fromJson(Map<String, dynamic>.from(e)))
          .toList();
      final byId = {for (final m in members) m.id: m};
      final meUserId = context.read<AuthProvider>().user?.id;
      String? myMemberId;
      for (final m in members) {
        if (meUserId != null &&
            (m.userId == meUserId || m.id == meUserId)) {
          myMemberId = m.id;
          break;
        }
      }
      setState(() {
        _members = members;
        _myMemberId = myMemberId;
        _isAdmin = isAdmin;
        _events = list.whereType<Map>().map((e) {
          final map = Map<String, dynamic>.from(e);
          final memberId =
              (map['memberId'] ?? map['member_id'] ?? '').toString();
          final member = byId[memberId];
          map['memberName'] =
              (map['memberName'] ?? member?.name ?? '').toString();
          map['userId'] = (map['userId'] ??
                  map['user_id'] ??
                  member?.userId ??
                  '')
              .toString();
          map['avatar'] = map['avatar'] ?? member?.avatar;
          return map;
        }).toList();
        _canAdd = canAdd;
      });
    } catch (e) {
      _error = e.toString();
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openEditor({Map<String, dynamic>? existing}) async {
    if (existing == null && !_canAdd) return;
    if (existing != null && !_canManage(existing)) return;
    final familyId = context.read<FamilySessionProvider>().familyId;
    if (familyId == null) return;

    final title = TextEditingController(
      text: existing?['title']?.toString() ?? '',
    );
    final notes = TextEditingController(
      text: existing?['notes']?.toString() ?? '',
    );
    var kind = _kind(existing ?? const {'kind': 'event'});
    if (!_kinds.contains(kind)) kind = 'event';
    var date = _eventDate(existing ?? {}) ?? (_selectedDay ?? DateTime.now());
    var repeats = existing?['repeatsYearly'] == true ||
        existing?['repeats_yearly'] == true ||
        kind == 'birthday' ||
        kind == 'anniversary';
    String? memberId =
        (existing?['memberId'] ?? existing?['member_id'])?.toString();
    if (!_isAdmin) {
      memberId = _myMemberId ?? memberId;
    }
    final choices = _memberChoices;

    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: AppTheme.canvas,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final bottomInset = MediaQuery.viewInsetsOf(ctx).bottom;
          final screenH = MediaQuery.sizeOf(ctx).height;
          return Padding(
            padding: EdgeInsets.only(
              left: 16,
              right: 16,
              // Keep Cancel / Save above keyboard + system nav.
              bottom: bottomInset + 16,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  existing == null ? 'Add event' : 'Edit event',
                  style: AppTheme.display(size: 20),
                ),
                const SizedBox(height: 12),
                // Scroll fields only — action buttons stay pinned below.
                ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: screenH * 0.48),
                  child: SingleChildScrollView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          children: [
                            for (final k in _kinds)
                              ChoiceChip(
                                label: Text(
                                  k[0].toUpperCase() + k.substring(1),
                                ),
                                selected: kind == k,
                                onSelected: (_) => setLocal(() {
                                  kind = k;
                                  if (k == 'birthday' ||
                                      k == 'anniversary') {
                                    repeats = true;
                                  }
                                }),
                              ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: title,
                          decoration: const InputDecoration(
                            labelText: 'Title *',
                          ),
                        ),
                        const SizedBox(height: 10),
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(DateFormat.yMMMd().format(date)),
                          trailing: const Icon(Icons.calendar_today),
                          onTap: () async {
                            final picked = await showDatePicker(
                              context: ctx,
                              firstDate: DateTime(1900),
                              lastDate: DateTime(2100),
                              initialDate: date,
                            );
                            if (picked != null) {
                              setLocal(() => date = picked);
                            }
                          },
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Repeats yearly'),
                          value: repeats,
                          onChanged: (v) => setLocal(() => repeats = v),
                        ),
                        DropdownButtonFormField<String?>(
                          // ignore: deprecated_member_use
                          value: memberId,
                          decoration: InputDecoration(
                            labelText: 'Member',
                            helperText: _isAdmin
                                ? 'Optional'
                                : 'You can only create events for yourself',
                          ),
                          items: [
                            if (_isAdmin)
                              const DropdownMenuItem(
                                value: null,
                                child: Text('None'),
                              ),
                            for (final m in choices)
                              DropdownMenuItem(
                                value: m.id,
                                child: Text(_isAdmin ? m.name : 'You'),
                              ),
                          ],
                          onChanged: _isAdmin
                              ? (v) => setLocal(() => memberId = v)
                              : null,
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: notes,
                          maxLines: 2,
                          decoration: const InputDecoration(
                            labelText: 'Notes (optional)',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    if (existing != null && _canManage(existing))
                      TextButton(
                        onPressed: () async {
                          final id = (existing['id'] ?? '').toString();
                          await context
                              .read<FamilyApiService>()
                              .deleteFamilyEvent(familyId, id);
                          if (ctx.mounted) Navigator.pop(ctx, true);
                        },
                        child: const Text(
                          'Delete',
                          style: TextStyle(color: Colors.red),
                        ),
                      ),
                    const Spacer(),
                    TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('Cancel'),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                      backgroundColor: AppTheme.accentPink,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: () => Navigator.pop(ctx, true),
                    child: Text(
                      existing == null ? 'Save event' : 'Save changes',
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );

    if (ok != true || !mounted) return;
    final lockedMemberId = _isAdmin ? memberId : (_myMemberId ?? memberId);
    final payload = {
      'title': title.text.trim().isEmpty ? kind : title.text.trim(),
      'kind': kind,
      'eventDate': DateFormat('yyyy-MM-dd').format(date),
      'repeatsYearly': repeats,
      'notes': notes.text.trim(),
      if (lockedMemberId != null && lockedMemberId.isNotEmpty)
        'memberId': lockedMemberId,
    };
    try {
      final api = context.read<FamilyApiService>();
      if (existing == null) {
        await api.createFamilyEvent(familyId, payload);
      } else {
        await api.updateFamilyEvent(
          familyId,
          (existing['id'] ?? '').toString(),
          payload,
        );
      }
      _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Color _kindColor(String kind) {
    return switch (kind) {
      'birthday' => const Color(0xFFEC4899),
      'anniversary' => const Color(0xFFF59E0B),
      _ => const Color(0xFF0EA5E9),
    };
  }

  bool _canWish(Map<String, dynamic> event) {
    final userId = (event['userId'] ?? '').toString();
    if (userId.isEmpty) return false;
    final me = context.read<AuthProvider>().user?.id;
    return me == null || userId != me;
  }

  Future<void> _openWish(Map<String, dynamic> event) async {
    if (!_canWish(event)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('This person does not have an account to message.'),
        ),
      );
      return;
    }
    final familyId = context.read<FamilySessionProvider>().familyId;
    if (familyId == null) return;
    final controller = TextEditingController(text: _wishDraft(event));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Send a wish'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              (event['memberName'] ?? event['title'] ?? 'Family member')
                  .toString(),
              style: AppTheme.body(weight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            Text(
              _kind(event),
              style: AppTheme.body(size: 12, color: AppTheme.muted),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Write a wish',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Send'),
          ),
        ],
      ),
    );
    final body = controller.text.trim();
    controller.dispose();
    if (ok != true || body.isEmpty || !mounted) return;
    try {
      await context.read<FamilyApiService>().sendFamilyChatMessage(
            familyId,
            (event['userId'] ?? '').toString(),
            body,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Wish sent to ${event['memberName'] ?? 'them'}',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final daysInMonth = DateUtils.getDaysInMonth(_month.year, _month.month);
    final firstWeekday = DateTime(_month.year, _month.month, 1).weekday % 7;

    return FtBrandedPage(
      title: 'Events',
      subtitle: 'Birthdays, anniversaries & celebrations',
      actions: [
        IconButton(
          onPressed: _load,
          icon: Icon(Icons.refresh_rounded, color: AppTheme.ink),
        ),
      ],
      floatingActionButton: _canAdd
          ? FloatingActionButton(
              heroTag: 'events-add-fab',
              onPressed: () => _openEditor(),
              backgroundColor: AppTheme.forest,
              foregroundColor: Colors.white,
              child: const Icon(Icons.add_rounded),
            )
          : null,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ResponsiveBody(
              child: RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: EdgeInsets.zero,
                children: [
                  if (_error != null)
                    Text(_error!, style: const TextStyle(color: Colors.red)),
                  Row(
                    children: [
                      IconButton(
                        onPressed: () => setState(() {
                          _month = DateTime(_month.year, _month.month - 1);
                        }),
                        icon: const Icon(Icons.chevron_left),
                      ),
                      Expanded(
                        child: Text(
                          DateFormat.yMMMM().format(_month),
                          textAlign: TextAlign.center,
                          style: AppTheme.display(size: 18),
                        ),
                      ),
                      IconButton(
                        onPressed: () => setState(() {
                          _month = DateTime(_month.year, _month.month + 1);
                        }),
                        icon: const Icon(Icons.chevron_right),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final k in _kinds)
                        Chip(
                          backgroundColor:
                              _kindColor(k).withValues(alpha: 0.14),
                          side: BorderSide(
                            color: _kindColor(k).withValues(alpha: 0.45),
                          ),
                          avatar: CircleAvatar(
                            backgroundColor: _kindColor(k),
                            radius: 6,
                          ),
                          label: Text(
                            '${k[0].toUpperCase()}${k.substring(1)} · ${_events.where((e) => _kind(e) == k).length}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: _kindColor(k).withValues(alpha: 1),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppTheme.card,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppTheme.borderSoft),
                    ),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            for (final d in const [
                              'S',
                              'M',
                              'T',
                              'W',
                              'T',
                              'F',
                              'S',
                            ])
                              Expanded(
                                child: Center(
                                  child: Text(
                                    d,
                                    style: AppTheme.body(
                                      size: 11,
                                      weight: FontWeight.w700,
                                      color: AppTheme.muted,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        GridView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: firstWeekday + daysInMonth,
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 7,
                            mainAxisSpacing: 4,
                            crossAxisSpacing: 4,
                          ),
                          itemBuilder: (_, i) {
                            if (i < firstWeekday) {
                              return const SizedBox.shrink();
                            }
                            final day = i - firstWeekday + 1;
                            final date =
                                DateTime(_month.year, _month.month, day);
                            final dayEvents = _events.where((e) {
                              final d = _eventDate(e);
                              return d != null &&
                                  d.month == date.month &&
                                  d.day == date.day;
                            }).toList();
                            final selected = _selectedDay != null &&
                                _selectedDay!.year == date.year &&
                                _selectedDay!.month == date.month &&
                                _selectedDay!.day == date.day;
                            return InkWell(
                              onTap: () => setState(() => _selectedDay = date),
                              borderRadius: BorderRadius.circular(10),
                              child: Container(
                                decoration: BoxDecoration(
                                  color: selected
                                      ? AppTheme.forest.withValues(alpha: 0.12)
                                      : null,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text(
                                      '$day',
                                      style: AppTheme.body(
                                        size: 12,
                                        weight: selected
                                            ? FontWeight.w800
                                            : FontWeight.w600,
                                      ),
                                    ),
                                    if (dayEvents.isNotEmpty)
                                      Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          for (final e
                                              in dayEvents.take(3))
                                            Container(
                                              width: 5,
                                              height: 5,
                                              margin:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 1,
                                              ),
                                              decoration: BoxDecoration(
                                                color: _kindColor(_kind(e)),
                                                shape: BoxShape.circle,
                                              ),
                                            ),
                                        ],
                                      ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    _selectedDay == null
                        ? 'Selected day'
                        : DateFormat.MMMEd().format(_selectedDay!),
                    style: AppTheme.body(weight: FontWeight.w800),
                  ),
                  const SizedBox(height: 8),
                  if (_forSelected.isEmpty)
                    Text(
                      'No events on this day',
                      style: AppTheme.body(color: AppTheme.muted, size: 13),
                    ),
                  ..._forSelected.map((e) {
                    final kind = _kind(e);
                    return Card(
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor:
                              _kindColor(kind).withValues(alpha: 0.15),
                          child: Icon(
                            Icons.event,
                            color: _kindColor(kind),
                            size: 18,
                          ),
                        ),
                        title: Text(e['title']?.toString() ?? 'Event'),
                        subtitle: Text(
                          [
                            kind,
                            if ((e['memberName'] ?? '').toString().isNotEmpty)
                              e['memberName'].toString(),
                            _eventDate(e) == null
                                ? ''
                                : DateFormat.yMMMd().format(_eventDate(e)!),
                          ].where((x) => x.isNotEmpty).join(' · '),
                        ),
                        trailing: _canWish(e)
                            ? IconButton(
                                tooltip: 'Send a wish',
                                onPressed: () => _openWish(e),
                                icon: const Icon(Icons.favorite_outline),
                              )
                            : null,
                        onTap: _canManage(e)
                            ? () => _openEditor(existing: e)
                            : null,
                      ),
                    );
                  }),
                  const SizedBox(height: 14),
                  Text(
                    'Coming up',
                    style: AppTheme.body(weight: FontWeight.w800),
                  ),
                  const SizedBox(height: 8),
                  ..._upcoming.map((e) {
                    final d = _eventDate(e);
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        Icons.celebration_outlined,
                        color: _kindColor(_kind(e)),
                      ),
                      title: Text(e['title']?.toString() ?? 'Event'),
                      subtitle: Text(
                        d == null ? '' : DateFormat.MMMd().format(d),
                      ),
                      trailing: _canWish(e)
                          ? IconButton(
                              tooltip: 'Send a wish',
                              onPressed: () => _openWish(e),
                              icon: const Icon(Icons.favorite_outline),
                            )
                          : null,
                      onTap: _canManage(e)
                          ? () => _openEditor(existing: e)
                          : null,
                    );
                  }),
                  const SizedBox(height: 80),
                ],
              ),
            ),
          ),
    );
  }
}
