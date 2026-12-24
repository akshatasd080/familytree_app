import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
import '../widgets/no_family_view.dart';
import '../widgets/avatar_preview_dialog.dart';

const _serif = 'Georgia';
const _serifFallback = ['Times New Roman', 'serif'];
const _hindiFallback = ['Noto Sans Devanagari', 'Nirmala UI', 'Mangal'];

/// Calm, premium palette from the web Relationship Finder.
class _P {
  static bool get dark => AppTheme.isDark;
  static Color get page => dark ? AppTheme.shellBg : const Color(0xFFF8F7F3);
  static Color get card => dark ? AppTheme.card : Colors.white;
  static Color get text => dark ? AppTheme.ink : const Color(0xFF1C1917);
  static Color get green =>
      dark ? const Color(0xFF6FC3A3) : const Color(0xFF1B5E47);
  static Color get greenDark =>
      dark ? const Color(0xFF8FD6BB) : const Color(0xFF134A38);
  static Color get gold =>
      dark ? const Color(0xFFD9B35E) : const Color(0xFFA67C2E);
  static Color get border =>
      dark ? AppTheme.borderSoft : const Color(0xFFE7E5E4);
  static Color get muted => dark ? AppTheme.muted : const Color(0xFF78716C);
  static Color get faint => const Color(0xFFA8A29E);
  static Color get soft => dark ? AppTheme.softFill : const Color(0xFFFAFAF9);
  static Color get faceBg => dark ? AppTheme.softFill : const Color(0xFFE7EFE9);
  static const button = Color(0xFF1B5E47);
  static const buttonDark = Color(0xFF134A38);
}

String _initialsOf(String? name) {
  final parts = (name ?? '?')
      .split(RegExp(r'\s+'))
      .where((p) => p.isNotEmpty)
      .map((p) => p[0])
      .join();
  final two = parts.length > 2 ? parts.substring(0, 2) : parts;
  return two.isEmpty ? '?' : two.toUpperCase();
}

String? _avatarOf(FamilyMember? m) {
  if (m == null) return null;
  final info = m.profileInfo;
  for (final raw in [
    m.avatar,
    info['avatar']?.toString(),
    info['profileImage']?.toString(),
  ]) {
    if (raw != null && raw.trim().isNotEmpty) return mediaUrl(raw);
  }
  return null;
}

class FamilyRelationshipScreen extends StatefulWidget {
  const FamilyRelationshipScreen({super.key});

  @override
  State<FamilyRelationshipScreen> createState() =>
      _FamilyRelationshipScreenState();
}

class _FamilyRelationshipScreenState extends State<FamilyRelationshipScreen>
    with FamilyIdReloadMixin {
  final _scroll = ScrollController();
  final _resultKey = GlobalKey();
  List<FamilyMember> _members = const [];
  List<Map<String, dynamic>> _relationships = const [];
  bool _loading = true;
  bool _finding = false;
  bool _copied = false;
  String? _error;
  String? _personA;
  String? _personB;
  RelationshipFindResult? _result;
  Timer? _copiedTimer;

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
    _copiedTimer?.cancel();
    _scroll.dispose();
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
      final members =
          (data['members'] is List ? data['members'] as List : const [])
              .whereType<Map>()
              .map((e) => FamilyMember.fromJson(Map<String, dynamic>.from(e)))
              .toList()
            ..sort(
              (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
            );
      final relationships =
          (data['relationships'] is List
                  ? data['relationships'] as List
                  : const [])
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

  void _toast(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _swap() {
    setState(() {
      final a = _personA;
      _personA = _personB;
      _personB = a;
      _result = null;
    });
  }

  void _run(String? a, String? b) {
    if (a == null || b == null || a.isEmpty || b.isEmpty) {
      _toast('Select both people');
      return;
    }
    setState(() => _finding = true);
    Future<void>.delayed(const Duration(milliseconds: 180), () {
      if (!mounted) return;
      final found = findRelationshipBetween(_members, _relationships, a, b);
      setState(() => _finding = false);
      if (!found.ok) {
        setState(() => _result = null);
        _toast(found.reason ?? 'Could not find relationship');
        return;
      }
      setState(() => _result = found);
      Future<void>.delayed(const Duration(milliseconds: 40), () {
        final ctx = _resultKey.currentContext;
        if (!mounted || ctx == null) return;
        Scrollable.ensureVisible(
          ctx,
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        );
      });
      if (!found.connected && mounted) {
        _toast('No direct tree path — label is from kinship rules.');
      }
    });
  }

  void _onReverse() {
    final r = _result;
    final fromId = r?.from?.id;
    final toId = r?.to?.id;
    if (fromId == null || toId == null) return;
    setState(() {
      _personA = toId;
      _personB = fromId;
    });
    _run(toId, fromId);
  }

  Future<void> _onCopy() async {
    final r = _result;
    if (r == null) return;
    final label = r.english ?? r.title ?? r.label ?? 'Relative';
    final hindi = (r.hindi ?? '').trim();
    final text =
        '${r.to?.name} is the $label${hindi.isNotEmpty ? ' ($hindi)' : ''} of ${r.from?.name}';
    try {
      await Clipboard.setData(ClipboardData(text: text));
      if (!mounted) return;
      setState(() => _copied = true);
      _copiedTimer?.cancel();
      _copiedTimer = Timer(const Duration(milliseconds: 1800), () {
        if (mounted) setState(() => _copied = false);
      });
    } catch (_) {
      if (mounted) _toast('Could not copy');
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = context.watch<FamilySessionProvider>();
    final familyName = session.current?.name ?? 'Family';

    return FtBrandedPage(
      title: 'Relationship Finder',
      subtitle:
          'See how any two people in your family are related, in English and Hindi.',
      scenicBackground: false,
      backgroundColor: _P.page,
      titleSize: 20,
      subtitleSize: 13,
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
            : session.familyId == null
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
            : ListView(
                controller: _scroll,
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 48),
                children: [
                  _buildFamilyLine(session, familyName),
                  const SizedBox(height: 16),
                  _buildPickerCard(),
                  const SizedBox(height: 16),
                  KeyedSubtree(
                    key: _resultKey,
                    child: _result != null && _result!.ok
                        ? _buildResult(_result!)
                        : const _EmptyResult(),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _buildFamilyLine(FamilySessionProvider session, String familyName) {
    if (session.families.length > 1) {
      final currentId = session.current?.id;
      return Align(
        alignment: Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const _FieldLabel('Family'),
              Container(
                height: 40,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: _P.card,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: _P.border),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: session.families.any((f) => f.id == currentId)
                        ? currentId
                        : null,
                    isExpanded: true,
                    icon: Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 18,
                      color: _P.faint,
                    ),
                    items: [
                      for (final f in session.families)
                        DropdownMenuItem(
                          value: f.id,
                          child: Text(
                            f.name,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: _P.text,
                            ),
                          ),
                        ),
                    ],
                    onChanged: (id) {
                      if (id == null || id == currentId) return;
                      final f = session.families.firstWhere((x) => x.id == id);
                      setState(() {
                        _personA = null;
                        _personB = null;
                        _result = null;
                      });
                      session.selectFamily(f);
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    return Text.rich(
      TextSpan(
        style: TextStyle(fontSize: 14, color: _P.muted),
        children: [
          TextSpan(
            text: familyName,
            style: TextStyle(fontWeight: FontWeight.w600, color: _P.text),
          ),
          if (_members.isNotEmpty)
            TextSpan(
              text: ' · ${_members.length} members',
              style: TextStyle(color: _P.faint),
            ),
        ],
      ),
    );
  }

  Widget _buildPickerCard() {
    final canFind = _personA != null && _personB != null && !_finding;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: _cardDecoration(),
      child: _members.isEmpty
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Column(
                children: [
                  Icon(Icons.groups_outlined, size: 32, color: _P.faint),
                  const SizedBox(height: 8),
                  Text(
                    'No members yet',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: _P.text,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Add people on Tree or Members first.',
                    style: TextStyle(fontSize: 13, color: _P.faint),
                  ),
                ],
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _PersonPicker(
                  label: 'From',
                  value: _personA,
                  members: _members,
                  excludeId: _personB,
                  onChanged: (id) => setState(() {
                    _personA = id;
                    _result = null;
                  }),
                ),
                const SizedBox(height: 12),
                Center(
                  child: Material(
                    color: _P.card,
                    shape: CircleBorder(side: BorderSide(color: _P.border)),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: (_personA == null && _personB == null)
                          ? null
                          : _swap,
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Icon(
                          Icons.swap_vert_rounded,
                          size: 20,
                          color: (_personA == null && _personB == null)
                              ? _P.faint.withValues(alpha: 0.5)
                              : _P.muted,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                _PersonPicker(
                  label: 'To',
                  value: _personB,
                  members: _members,
                  excludeId: _personA,
                  onChanged: (id) => setState(() {
                    _personB = id;
                    _result = null;
                  }),
                ),
                const SizedBox(height: 18),
                SizedBox(
                  height: 48,
                  child: FilledButton(
                    onPressed: canFind ? () => _run(_personA, _personB) : null,
                    style: FilledButton.styleFrom(
                      backgroundColor: _P.button,
                      disabledBackgroundColor: _P.buttonDark.withValues(
                        alpha: 0.4,
                      ),
                      foregroundColor: Colors.white,
                      disabledForegroundColor: Colors.white.withValues(
                        alpha: 0.9,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: _finding
                        ? const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              ),
                              SizedBox(width: 8),
                              Text(
                                'Finding…',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          )
                        : const Text(
                            'Find Relationship',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                  ),
                ),
              ],
            ),
    );
  }

  BoxDecoration _cardDecoration() => BoxDecoration(
    color: _P.card,
    borderRadius: BorderRadius.circular(12),
    border: Border.all(color: _P.border),
    boxShadow: [
      BoxShadow(
        color: const Color(0xFF14231D).withValues(alpha: 0.06),
        blurRadius: 18,
        offset: const Offset(0, 8),
      ),
    ],
  );

  Widget _buildResult(RelationshipFindResult r) {
    final label = r.english ?? r.title ?? r.label ?? 'Relative';
    final hindi = (r.hindi ?? '').trim();
    final degrees = r.degrees;
    final showChain =
        degrees != null &&
        degrees > 1 &&
        r.chain.isNotEmpty &&
        r.chain.toLowerCase() != label.toLowerCase();
    final meta = <String>[
      if (degrees != null) '$degrees ${degrees == 1 ? 'step' : 'steps'} apart',
      r.connected ? 'Connected in tree' : 'From kinship rules',
    ];
    final toFirst = (r.to?.name ?? 'B').split(' ').first;

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: _cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Answer
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    _inlinePerson(r.to, 'Person B'),
                    Text('is', style: TextStyle(fontSize: 13, color: _P.faint)),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(child: _inlinePerson(r.from, 'Person A')),
                        Text(
                          "'s",
                          style: TextStyle(fontSize: 13, color: _P.faint),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  label,
                  style: TextStyle(
                    fontFamily: _serif,
                    fontFamilyFallback: _serifFallback,
                    fontSize: 26,
                    height: 1.2,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.3,
                    color: _P.greenDark,
                  ),
                ),
                if (hindi.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    hindi,
                    style: TextStyle(
                      fontFamilyFallback: _hindiFallback,
                      fontSize: 18,
                      height: 1.3,
                      color: _P.gold,
                    ),
                  ),
                ],
                if (meta.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text.rich(
                    TextSpan(
                      style: TextStyle(fontSize: 11, color: _P.faint),
                      children: [
                        for (var i = 0; i < meta.length; i++) ...[
                          if (i > 0)
                            TextSpan(
                              text: '  •  ',
                              style: TextStyle(
                                color: _P.faint.withValues(alpha: 0.7),
                              ),
                            ),
                          TextSpan(text: meta[i]),
                        ],
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _onReverse,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 32),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        foregroundColor: _P.text,
                        side: BorderSide(color: _P.border),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(6),
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                      icon: Icon(
                        Icons.repeat_rounded,
                        size: 13,
                        color: _P.muted,
                      ),
                      label: Text(
                        "From $toFirst's side",
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: _onCopy,
                      style: TextButton.styleFrom(
                        minimumSize: const Size(0, 32),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        foregroundColor: _P.muted,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(6),
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                      icon: Icon(
                        _copied ? Icons.check_rounded : Icons.copy_rounded,
                        size: 13,
                        color: _copied ? _P.green : _P.muted,
                      ),
                      label: Text(
                        _copied ? 'Copied' : 'Copy',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // How they connect
          if (showChain)
            Container(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
              decoration: BoxDecoration(
                color: _P.soft,
                border: Border(top: BorderSide(color: _P.border)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const _SectionTitle(
                    'How they connect',
                    sub: 'रिश्ते की कड़ी',
                  ),
                  if (r.chainParts.length > 1) ...[
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        Container(
                          padding: const EdgeInsets.fromLTRB(2, 2, 10, 2),
                          decoration: BoxDecoration(
                            color: _P.card,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: _P.border),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _Face(member: r.from, size: 20, ring: false),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  r.from?.name ?? '',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w500,
                                    color: _P.text,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        for (final part in r.chainParts) ...[
                          Icon(
                            Icons.arrow_forward_rounded,
                            size: 12,
                            color: _P.faint.withValues(alpha: 0.7),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: _P.card,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: _P.border),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  part.hi,
                                  style: TextStyle(
                                    fontFamilyFallback: _hindiFallback,
                                    fontSize: 12,
                                    height: 1.25,
                                    fontWeight: FontWeight.w500,
                                    color: _P.text,
                                  ),
                                ),
                                Text(
                                  part.en,
                                  style: TextStyle(
                                    fontSize: 10,
                                    height: 1.25,
                                    color: _P.faint,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 12),
                  ],
                  Text(
                    '${r.from?.name} के ${r.chainHindi}',
                    style: TextStyle(
                      fontFamilyFallback: _hindiFallback,
                      fontSize: 13,
                      height: 1.5,
                      color: _P.green,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    "${r.from?.name}'s ${r.chain.toLowerCase()}",
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.5,
                      color: _P.muted,
                    ),
                  ),
                ],
              ),
            ),

          // Family path
          if (r.path.length > 2)
            Container(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: _P.border)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _SectionTitle('Family path', sub: '${r.path.length} people'),
                  _buildPathTimeline(r.path),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _inlinePerson(FamilyMember? member, String fallback) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _Face(member: member, size: 32, preview: true),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            member?.name ?? fallback,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: _P.text,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPathTimeline(List<FamilyMember> path) {
    return Container(
      margin: const EdgeInsets.only(left: 11),
      decoration: BoxDecoration(
        border: Border(left: BorderSide(color: _P.border)),
      ),
      child: Column(
        children: [
          for (var i = 0; i < path.length; i++)
            Padding(
              padding: EdgeInsets.only(
                left: 20,
                bottom: i == path.length - 1 ? 0 : 10,
              ),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    left: -24.5,
                    top: 9,
                    child: Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: i == 0
                            ? _P.green
                            : i == path.length - 1
                            ? _P.gold
                            : const Color(0xFFCFCDC4),
                        boxShadow: [BoxShadow(color: _P.card, spreadRadius: 4)],
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      _Face(member: path[i], size: 28, preview: true),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          path[i].name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: _P.text,
                          ),
                        ),
                      ),
                      if (i == 0 || i == path.length - 1)
                        Text(
                          i == 0 ? 'START' : 'END',
                          style: TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 1.2,
                            color: i == 0 ? _P.green : _P.gold,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        text.toUpperCase(),
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.2,
          color: _P.muted,
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title, {this.sub});
  final String title;
  final String? sub;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text(
            title.toUpperCase(),
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              letterSpacing: 1.6,
              color: _P.muted,
            ),
          ),
          if (sub != null) ...[
            const SizedBox(width: 8),
            Text(
              sub!,
              style: TextStyle(
                fontFamilyFallback: _hindiFallback,
                fontSize: 10,
                color: _P.faint,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _EmptyResult extends StatelessWidget {
  const _EmptyResult();

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _DashedBorderPainter(
        color: _P.faint.withValues(alpha: 0.6),
        radius: 12,
      ),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Your result appears here',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: _P.text,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Choose two people and tap Find Relationship.',
              style: TextStyle(fontSize: 14, color: _P.faint),
            ),
          ],
        ),
      ),
    );
  }
}

class _DashedBorderPainter extends CustomPainter {
  const _DashedBorderPainter({required this.color, required this.radius});
  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)),
      );
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        canvas.drawPath(metric.extractPath(distance, distance + 5), paint);
        distance += 9;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedBorderPainter old) =>
      old.color != color || old.radius != radius;
}

/// Round avatar with initials fallback; tap opens the photo preview.
class _Face extends StatelessWidget {
  const _Face({
    required this.member,
    required this.size,
    this.preview = false,
    this.ring = true,
  });

  final FamilyMember? member;
  final double size;
  final bool preview;
  final bool ring;

  @override
  Widget build(BuildContext context) {
    final src = _avatarOf(member);
    final fontSize = (size * 0.34).clamp(10.0, 100.0).toDouble();
    final face = Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: _P.faceBg,
        border: ring
            ? Border.all(color: Colors.black.withValues(alpha: 0.1))
            : null,
      ),
      child: src != null
          ? CachedNetworkImage(
              imageUrl: src,
              width: size,
              height: size,
              fit: BoxFit.cover,
              errorWidget: (_, _, _) => _initials(fontSize),
              placeholder: (_, _) => _initials(fontSize),
            )
          : _initials(fontSize),
    );
    if (preview && src != null) {
      return AvatarPreviewTap(src: src, name: member?.name, child: face);
    }
    return face;
  }

  Widget _initials(double fontSize) => Text(
    _initialsOf(member?.name),
    style: TextStyle(
      fontSize: fontSize,
      fontWeight: FontWeight.w600,
      color: _P.green,
    ),
  );
}

class _PersonPicker extends StatelessWidget {
  const _PersonPicker({
    required this.label,
    required this.value,
    required this.members,
    required this.onChanged,
    this.excludeId,
  });

  final String label;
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
        _FieldLabel(label),
        InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () async {
            final picked = await showModalBottomSheet<String>(
              context: context,
              isScrollControlled: true,
              useSafeArea: true,
              backgroundColor: _P.card,
              shape: const RoundedRectangleBorder(
                borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
              ),
              builder: (ctx) => _PersonSearchSheet(
                members: members,
                excludeId: excludeId,
                selectedId: value,
              ),
            );
            if (picked != null) onChanged(picked);
          },
          child: Container(
            height: 52,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: _P.border),
              color: _P.card,
            ),
            child: Row(
              children: [
                if (selected != null)
                  _Face(member: selected, size: 36)
                else
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: _P.soft,
                    ),
                    child: Icon(
                      Icons.groups_outlined,
                      size: 18,
                      color: _P.faint,
                    ),
                  ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    selected?.name ?? 'Choose someone…',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: selected == null
                          ? FontWeight.w400
                          : FontWeight.w600,
                      color: selected == null ? _P.faint : _P.text,
                    ),
                  ),
                ),
                Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 22,
                  color: _P.faint,
                ),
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
    final list = widget.members
        .where((m) {
          if (m.id == widget.excludeId) return false;
          if (q.isEmpty) return true;
          final hay = '${m.name} ${m.relationship ?? ''} ${m.phone ?? ''}'
              .toLowerCase();
          return hay.contains(q);
        })
        .take(50)
        .toList();

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 10),
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: _P.border,
              borderRadius: BorderRadius.circular(999),
            ),
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Icon(Icons.search_rounded, size: 16, color: _P.faint),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _query,
                    autofocus: true,
                    onChanged: (_) => setState(() {}),
                    style: TextStyle(fontSize: 13, color: _P.text),
                    decoration: InputDecoration(
                      hintText: 'Search by name…',
                      hintStyle: TextStyle(fontSize: 13, color: _P.faint),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      filled: false,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                  ),
                ),
                if (_query.text.isNotEmpty)
                  InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => setState(_query.clear),
                    child: Padding(
                      padding: const EdgeInsets.all(2),
                      child: Icon(Icons.close, size: 16, color: _P.faint),
                    ),
                  ),
              ],
            ),
          ),
          Divider(height: 1, color: _P.border),
          SizedBox(
            height: MediaQuery.sizeOf(context).height * 0.45,
            child: list.isEmpty
                ? Center(
                    child: Text(
                      'No members found',
                      style: TextStyle(fontSize: 12, color: _P.faint),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    itemCount: list.length,
                    itemBuilder: (_, i) {
                      final m = list[i];
                      final selected = m.id == widget.selectedId;
                      return InkWell(
                        onTap: () => Navigator.pop(context, m.id),
                        child: Container(
                          color: selected
                              ? _P.green.withValues(alpha: 0.08)
                              : null,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 8,
                          ),
                          child: Row(
                            children: [
                              _Face(member: m, size: 26),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  m.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                    color: _P.text,
                                  ),
                                ),
                              ),
                              if (selected)
                                Icon(
                                  Icons.check_rounded,
                                  size: 16,
                                  color: _P.green,
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
