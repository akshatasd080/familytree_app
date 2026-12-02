import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../app/theme.dart';
import '../../../../core/mixins/family_id_reload_mixin.dart';
import '../../../../core/utils/media_url.dart';
import '../../../../core/widgets/ft_branded_page.dart';
import '../../../../core/widgets/responsive.dart';
import '../../../auth/presentation/providers/auth_providers.dart';
import '../../data/family_api_service.dart';
import '../../data/models/family_models.dart';
import '../../domain/relationship_finder.dart';
import '../providers/family_providers.dart';

class FamilyRelationshipScreen extends StatefulWidget {
  const FamilyRelationshipScreen({super.key});

  @override
  State<FamilyRelationshipScreen> createState() =>
      _FamilyRelationshipScreenState();
}

class _FamilyRelationshipScreenState extends State<FamilyRelationshipScreen>
    with FamilyIdReloadMixin {
  List<FamilyMember> _members = const [];
  List<Map<String, dynamic>> _relationships = const [];
  bool _loading = true;
  bool _finding = false;
  String? _error;
  String? _personA;
  String? _personB;
  RelationshipFindResult? _result;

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
    final session = context.read<FamilySessionProvider>();
    if (session.familyId == null) await session.loadMine();
    if (!mounted) return;
    final familyId = session.familyId;
    if (familyId == null) {
      setState(() {
        _loading = false;
        _error = 'No family selected';
      });
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
      _result = null;
    });

    try {
      final api = context.read<FamilyApiService>();
      final res = await api.getFamilyTree(familyId, params: {'scope': 'full'});
      if (!mounted) return;
      final data = res.data is Map
          ? Map<String, dynamic>.from(res.data as Map)
          : <String, dynamic>{};
      final members = (data['members'] is List ? data['members'] as List : const [])
          .whereType<Map>()
          .map((e) => FamilyMember.fromJson(Map<String, dynamic>.from(e)))
          .toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      final relationships =
          (data['relationships'] is List ? data['relationships'] as List : const [])
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();

      final meUserId = context.read<AuthProvider>().user?.id;
      String? defaultA = _personA;
      if (defaultA == null || !members.any((m) => m.id == defaultA)) {
        FamilyMember? me;
        for (final m in members) {
          if (meUserId != null && m.userId == meUserId) {
            me = m;
            break;
          }
        }
        if (me == null) {
          for (final m in members) {
            if (m.isSiteCreator) {
              me = m;
              break;
            }
          }
        }
        defaultA = me?.id;
      }

      setState(() {
        _members = members;
        _relationships = relationships;
        _personA = defaultA;
        if (_personB != null && !members.any((m) => m.id == _personB)) {
          _personB = null;
        }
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

  void _swap() {
    setState(() {
      final a = _personA;
      _personA = _personB;
      _personB = a;
      _result = null;
    });
  }

  void _find() {
    if (_personA == null || _personB == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Select both people')),
      );
      return;
    }
    setState(() => _finding = true);
    Future<void>.delayed(const Duration(milliseconds: 120), () {
      if (!mounted) return;
      final found = findRelationshipBetween(
        _members,
        _relationships,
        _personA,
        _personB,
      );
      setState(() {
        _finding = false;
        if (!found.ok) {
          _result = null;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(found.reason ?? 'Could not find relationship')),
          );
          return;
        }
        _result = found;
        if (!found.connected) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'No direct tree path — label is from kinship rules.',
              ),
            ),
          );
        }
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final familyName =
        context.watch<FamilySessionProvider>().current?.name ?? 'Family';

    return FtBrandedPage(
      title: 'Relationship',
      subtitle: 'Find how two people are related · $familyName',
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
                : ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                    children: [
                      FtSoftCard(
                        child: Column(
                          children: [
                            _PersonPicker(
                              label: 'Person A',
                              hint: 'From their point of view',
                              value: _personA,
                              members: _members,
                              excludeId: _personB,
                              onChanged: (id) => setState(() {
                                _personA = id;
                                _result = null;
                              }),
                            ),
                            const SizedBox(height: 10),
                            Center(
                              child: IconButton.filledTonal(
                                onPressed: _swap,
                                tooltip: 'Swap',
                                icon: const Icon(Icons.swap_vert_rounded),
                              ),
                            ),
                            const SizedBox(height: 10),
                            _PersonPicker(
                              label: 'Person B',
                              hint: 'Who are they to Person A?',
                              value: _personB,
                              members: _members,
                              excludeId: _personA,
                              onChanged: (id) => setState(() {
                                _personB = id;
                                _result = null;
                              }),
                            ),
                            const SizedBox(height: 16),
                            SizedBox(
                              width: double.infinity,
                              child: FilledButton.icon(
                                onPressed: _finding ? null : _find,
                                style: FilledButton.styleFrom(
                                  backgroundColor: AppTheme.forest,
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 14),
                                ),
                                icon: _finding
                                    ? const SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: Colors.white,
                                        ),
                                      )
                                    : const Icon(Icons.favorite_rounded),
                                label: Text(
                                  _finding ? 'Finding…' : 'Find relationship',
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (_result != null && _result!.ok) ...[
                        const SizedBox(height: 16),
                        FtSoftCard(
                          child: Column(
                            children: [
                              Text(
                                'For ${_result!.from?.name ?? 'Person A'}',
                                style: AppTheme.body(
                                  size: 12,
                                  color: AppTheme.muted,
                                  weight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                _result!.to?.name ?? 'Person B',
                                style: AppTheme.display(size: 24),
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'is their',
                                style: AppTheme.body(
                                  size: 13,
                                  color: AppTheme.muted,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'English',
                                style: AppTheme.body(
                                  size: 10,
                                  weight: FontWeight.w700,
                                  color: AppTheme.muted,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                _result!.title ?? _result!.label ?? 'Relative',
                                style: AppTheme.display(
                                  size: 22,
                                  color: AppTheme.forestDark,
                                ),
                                textAlign: TextAlign.center,
                              ),
                              if ((_result!.hindi ?? '').isNotEmpty) ...[
                                const SizedBox(height: 10),
                                Text(
                                  'हिंदी',
                                  style: AppTheme.body(
                                    size: 10,
                                    weight: FontWeight.w700,
                                    color: AppTheme.muted,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  _result!.hindi!,
                                  style: AppTheme.body(
                                    size: 20,
                                    weight: FontWeight.w700,
                                    color: AppTheme.forest,
                                  ),
                                  textAlign: TextAlign.center,
                                ),
                              ],
                              if (_result!.degrees != null) ...[
                                const SizedBox(height: 10),
                                Text(
                                  _result!.degrees == 0
                                      ? 'Same person'
                                      : '${_result!.degrees} step${_result!.degrees == 1 ? '' : 's'} on the tree',
                                  style: AppTheme.body(
                                    size: 12,
                                    color: AppTheme.muted,
                                  ),
                                ),
                              ],
                              if (_result!.path.length >= 2) ...[
                                const SizedBox(height: 16),
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    'Path',
                                    style: AppTheme.body(
                                      weight: FontWeight.w800,
                                      size: 13,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 8,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    for (var i = 0;
                                        i < _result!.path.length;
                                        i++) ...[
                                      if (i > 0)
                                        Icon(
                                          Icons.arrow_forward_rounded,
                                          size: 16,
                                          color: AppTheme.muted,
                                        ),
                                      _PathChip(member: _result!.path[i]),
                                    ],
                                  ],
                                ),
                                if (_result!.via.isNotEmpty) ...[
                                  const SizedBox(height: 10),
                                  Text(
                                    'Via: ${_result!.via.map((m) => m.name).join(', ')}',
                                    style: AppTheme.body(
                                      size: 12,
                                      color: AppTheme.muted,
                                    ),
                                  ),
                                ],
                              ],
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
      ),
    );
  }
}

class _PersonPicker extends StatelessWidget {
  const _PersonPicker({
    required this.label,
    required this.hint,
    required this.value,
    required this.members,
    required this.onChanged,
    this.excludeId,
  });

  final String label;
  final String hint;
  final String? value;
  final List<FamilyMember> members;
  final String? excludeId;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    FamilyMember? selected;
    for (final m in members) {
      if (m.id == value) {
        selected = m;
        break;
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: AppTheme.body(weight: FontWeight.w800, size: 13),
        ),
        const SizedBox(height: 2),
        Text(
          hint,
          style: AppTheme.body(size: 11, color: AppTheme.muted),
        ),
        const SizedBox(height: 8),
        InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () async {
            final picked = await showModalBottomSheet<String>(
              context: context,
              isScrollControlled: true,
              useSafeArea: true,
              backgroundColor: AppTheme.canvas,
              builder: (ctx) => _PersonSearchSheet(
                members: members,
                excludeId: excludeId,
                selectedId: value,
              ),
            );
            if (picked != null) onChanged(picked);
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppTheme.border),
              color: AppTheme.card,
            ),
            child: Row(
              children: [
                _Avatar(member: selected, size: 36),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    selected?.name ?? 'Choose someone…',
                    style: AppTheme.body(
                      weight: selected == null
                          ? FontWeight.w500
                          : FontWeight.w700,
                      color: selected == null ? AppTheme.muted : AppTheme.ink,
                    ),
                  ),
                ),
                Icon(Icons.expand_more_rounded, color: AppTheme.muted),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _PersonSearchSheet extends StatefulWidget {
  const _PersonSearchSheet({
    required this.members,
    this.excludeId,
    this.selectedId,
  });

  final List<FamilyMember> members;
  final String? excludeId;
  final String? selectedId;

  @override
  State<_PersonSearchSheet> createState() => _PersonSearchSheetState();
}

class _PersonSearchSheetState extends State<_PersonSearchSheet> {
  final _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = _query.text.trim().toLowerCase();
    final list = widget.members.where((m) {
      if (m.id == widget.excludeId) return false;
      if (q.isEmpty) return true;
      final hay =
          '${m.name} ${m.relationship ?? ''} ${m.phone ?? ''}'.toLowerCase();
      return hay.contains(q);
    }).take(50).toList();

    return Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 12,
        bottom: MediaQuery.viewInsetsOf(context).bottom + 16,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: AppTheme.border,
              borderRadius: BorderRadius.circular(999),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _query,
            autofocus: true,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: 'Search people…',
              prefixIcon: const Icon(Icons.search_rounded),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: MediaQuery.sizeOf(context).height * 0.45,
            child: list.isEmpty
                ? Center(
                    child: Text(
                      'No matches',
                      style: AppTheme.body(color: AppTheme.muted),
                    ),
                  )
                : ListView.builder(
                    itemCount: list.length,
                    itemBuilder: (_, i) {
                      final m = list[i];
                      final selected = m.id == widget.selectedId;
                      return ListTile(
                        leading: _Avatar(member: m, size: 40),
                        title: Text(
                          m.name,
                          style: AppTheme.body(weight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          m.relationship ?? 'Family',
                          style: AppTheme.body(
                            size: 12,
                            color: AppTheme.muted,
                          ),
                        ),
                        trailing: selected
                            ? Icon(Icons.check_circle, color: AppTheme.forest)
                            : null,
                        onTap: () => Navigator.pop(context, m.id),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _PathChip extends StatelessWidget {
  const _PathChip({required this.member});

  final FamilyMember member;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: AppTheme.forest.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: AppTheme.borderSoft),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _Avatar(member: member, size: 22),
          const SizedBox(width: 6),
          Text(
            member.name,
            style: AppTheme.body(size: 12, weight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.member, required this.size});

  final FamilyMember? member;
  final double size;

  @override
  Widget build(BuildContext context) {
    final url = mediaUrl(member?.avatar);
    return CircleAvatar(
      radius: size / 2,
      backgroundColor: AppTheme.forest.withValues(alpha: 0.12),
      backgroundImage: url != null ? NetworkImage(url) : null,
      child: url == null
          ? Text(
              (member?.name.isNotEmpty == true)
                  ? member!.name[0].toUpperCase()
                  : '?',
              style: AppTheme.body(
                size: size * 0.35,
                weight: FontWeight.w800,
                color: AppTheme.forest,
              ),
            )
          : null,
    );
  }
}
