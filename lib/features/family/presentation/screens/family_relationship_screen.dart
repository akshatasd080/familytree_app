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
                        _RelationshipResultCard(result: _result!),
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

class _RelationshipResultCard extends StatelessWidget {
  const _RelationshipResultCard({required this.result});

  final RelationshipFindResult result;

  @override
  Widget build(BuildContext context) {
    final from = result.from;
    final to = result.to;
    final english = result.title ?? result.label ?? 'Relative';
    final hindi = (result.hindi ?? '').trim();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 22, 18, 20),
      decoration: BoxDecoration(
        color: AppTheme.isDark
            ? AppTheme.unreadFill
            : const Color(0xFFF0F7F4),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppTheme.borderSoft),
      ),
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _ResultPersonColumn(
                  member: from,
                  label: 'PERSON A',
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 22),
                child: Icon(
                  Icons.arrow_forward_rounded,
                  size: 22,
                  color: AppTheme.forest,
                ),
              ),
              Expanded(
                child: _ResultPersonColumn(
                  member: to,
                  label: 'PERSON B',
                ),
              ),
            ],
          ),
          const SizedBox(height: 28),
          Text(
            'ENGLISH',
            style: AppTheme.body(
              size: 11,
              weight: FontWeight.w700,
              color: AppTheme.muted,
              height: 1.2,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            english,
            style: AppTheme.display(
              size: 34,
              color: AppTheme.ink,
            ),
            textAlign: TextAlign.center,
          ),
          if (hindi.isNotEmpty) ...[
            const SizedBox(height: 18),
            Text(
              'हिंदी',
              style: AppTheme.body(
                size: 11,
                weight: FontWeight.w700,
                color: AppTheme.muted,
                height: 1.2,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              hindi,
              style: AppTheme.display(
                size: 30,
                color: AppTheme.forest,
              ),
              textAlign: TextAlign.center,
            ),
          ],
          const SizedBox(height: 22),
          Text.rich(
            TextSpan(
              style: AppTheme.body(
                size: 14,
                color: AppTheme.inkSoft,
                height: 1.45,
              ),
              children: [
                TextSpan(
                  text: to?.name ?? 'Person B',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const TextSpan(text: ' is the '),
                TextSpan(
                  text: english,
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: AppTheme.forest,
                  ),
                ),
                const TextSpan(text: ' of '),
                TextSpan(
                  text: from?.name ?? 'Person A',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                if (hindi.isNotEmpty) ...[
                  const TextSpan(text: ' · '),
                  TextSpan(
                    text: hindi,
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: AppTheme.forest,
                    ),
                  ),
                ],
              ],
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _ResultPersonColumn extends StatelessWidget {
  const _ResultPersonColumn({
    required this.member,
    required this.label,
  });

  final FamilyMember? member;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _Avatar(member: member, size: 64, dualInitials: true),
        const SizedBox(height: 10),
        Text(
          member?.name ?? '—',
          style: AppTheme.body(
            size: 15,
            weight: FontWeight.w800,
            color: AppTheme.ink,
            height: 1.25,
          ),
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: AppTheme.body(
            size: 10,
            weight: FontWeight.w700,
            color: AppTheme.muted,
            height: 1.2,
          ),
        ),
      ],
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({
    required this.member,
    required this.size,
    this.dualInitials = false,
  });

  final FamilyMember? member;
  final double size;
  final bool dualInitials;

  String get _initials {
    final name = (member?.name ?? '').trim();
    if (name.isEmpty) return '?';
    final parts = name
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (!dualInitials || parts.length == 1) {
      return parts.first[0].toUpperCase();
    }
    return '${parts.first[0]}${parts[1][0]}'.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final url = mediaUrl(member?.avatar);
    return CircleAvatar(
      radius: size / 2,
      backgroundColor: AppTheme.forest.withValues(alpha: dualInitials ? 0.85 : 0.12),
      backgroundImage: url != null ? NetworkImage(url) : null,
      child: url == null
          ? Text(
              _initials,
              style: AppTheme.body(
                size: size * (dualInitials && _initials.length > 1 ? 0.28 : 0.35),
                weight: FontWeight.w800,
                color: dualInitials ? Colors.white : AppTheme.forest,
              ),
            )
          : null,
    );
  }
}
