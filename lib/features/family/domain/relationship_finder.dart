import '../data/models/family_models.dart';
import 'ego_tree.dart' show MemberMap;
import 'family_graph_layout.dart';
import 'kinship.dart';

/// Hindi (Devanagari) only — no Hinglish/romanized forms.
const _hindi = <String, String>{
  'you': 'आप',
  'father': 'पापा',
  'mother': 'माँ',
  'parent': 'अभिभावक',
  'son': 'बेटा',
  'daughter': 'बेटी',
  'child': 'बच्चा',
  'brother': 'भाई',
  'sister': 'बहन',
  'sibling': 'भाई-बहन',
  'husband': 'पति',
  'wife': 'पत्नी',
  'spouse': 'जीवनसाथी',
  'grandfather': 'दादा / नाना',
  'grandmother': 'दादी / नानी',
  'grandparent': 'दादा-दादी',
  'grandson': 'पोता / नवासा',
  'granddaughter': 'पोती / नवासी',
  'grandchild': 'पोता-पोती',
  'uncle': 'चाचा / मामा',
  'aunt': 'बुआ / मामी',
  'uncle / aunt': 'चाचा / बुआ',
  'nephew': 'भतीजा',
  'niece': 'भतीजी',
  'nephew / niece': 'भतीजा / भतीजी',
  'cousin': 'चचेरा भाई / चचेरी बहन',
  'cousin-in-law': 'साला / साली',
  'brother-in-law': 'साला / जीजा',
  'sister-in-law': 'साली / भाभी',
  'sibling-in-law': 'साला / साली',
  'father-in-law': 'ससुर',
  'mother-in-law': 'सास',
  'parent-in-law': 'ससुर / सास',
  'son-in-law': 'दामाद',
  'daughter-in-law': 'बहू',
  'child-in-law': 'दामाद / बहू',
  'great-grandfather': 'परदादा',
  'great-grandmother': 'परदादी',
  'great-grandparent': 'परदादा / परदादी',
  'great-uncle': 'ताऊ / मामा',
  'great-aunt': 'ताई / बुआ',
  'great-uncle / aunt': 'ताऊ / ताई',
  'relative': 'रिश्तेदार',
};

String _normalizeLabel(String? label) => (label ?? '')
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'[–—]'), '-')
    // Drop legacy Hinglish suffix e.g. "Son (Beta)" → "son"
    .replaceAll(RegExp(r'\s*\([^)]*\)\s*$'), '');

/// Strip legacy "English (Hinglish)" wrappers from display labels.
String englishRelationLabel(String? label) {
  final raw = (label ?? 'Relative').trim();
  if (raw.isEmpty) return 'Relative';
  return raw.replaceAll(RegExp(r'\s*\([^)]*\)\s*$'), '').trim();
}

String? hindiForRelation(String? label) => _hindi[_normalizeLabel(label)];

({String title, String hindi}) formatRelationTitle(String? label) {
  final base = englishRelationLabel(label);
  final hi = hindiForRelation(base);
  return (title: base, hindi: hi ?? '');
}

MemberMap _memberToMap(FamilyMember m) => {
  'id': m.id,
  'userId': m.userId,
  'user_id': m.userId,
  'name': m.name,
  'relationship': m.relationship,
  'status': m.status,
  'email': m.email,
  'phone': m.phone,
  'avatar': m.avatar,
  'gender': m.gender,
  'location': m.location,
  'isAdmin': m.isAdmin,
  'isOwner': m.isOwner,
  'isAlive': m.isAlive,
  'profileInfo': m.profileInfo,
  'profile_info': m.profileInfo,
};

Map<String, String> rolesRelativeToFocus(
  List<FamilyMember> members,
  List<Map<String, dynamic>> relationships,
  String focusId,
) {
  final maps = members.map(_memberToMap).toList();
  final layout = buildFamilyLayout(maps, relationships, focusId, focusId);
  return {
    for (final node in layout.nodes)
      node['id']
          .toString(): (node['treeRole']?.toString().trim().isNotEmpty == true)
          ? node['treeRole'].toString()
          : 'Relative',
  };
}

/// `kinOf()` from the layout, plus brother/sister edges that have no shared
/// parent yet (web `kinLookup`).
KinLookup _kinLookup(
  List<MemberMap> maps,
  List<Map<String, dynamic>> relationships,
) {
  final layout = buildFamilyLayout(maps, relationships);
  final byId = <String, MemberMap>{
    for (final m in maps) (m['id'] ?? '').toString(): m,
  };
  final extra = <String, List<MemberMap>>{};
  for (final edge in relationships) {
    final type = (edge['type'] ?? edge['relationship_type'] ?? '')
        .toString()
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r"['’]"), '')
        .replaceAll(RegExp(r'[\s-]+'), '_');
    if (type != 'brother' && type != 'sister') continue;
    final a = (edge['source'] ?? '').toString();
    final b = (edge['target'] ?? '').toString();
    for (final (x, y) in [(a, b), (b, a)]) {
      final other = byId[y];
      if (other == null) continue;
      extra.putIfAbsent(x, () => <MemberMap>[]).add(other);
    }
  }
  final cache = <String, Map<String, List<MemberMap>>>{};
  return (id) => cache.putIfAbsent(id, () {
    final kin = layout.kinOf(id);
    return {
      ...kin,
      'siblings': [
        ...(kin['siblings'] ?? const <MemberMap>[]),
        ...(extra[id] ?? const <MemberMap>[]),
      ],
    };
  });
}

class RelationshipFindResult {
  const RelationshipFindResult({
    required this.ok,
    this.reason,
    this.label,
    this.title,
    this.english,
    this.hindi,
    this.from,
    this.to,
    this.path = const [],
    this.via = const [],
    this.degrees,
    this.chain = '',
    this.chainHindi = '',
    this.chainParts = const [],
    this.connected = false,
  });

  final bool ok;
  final String? reason;
  final String? label;
  final String? title;
  final String? english;
  final String? hindi;
  final FamilyMember? from;
  final FamilyMember? to;
  final List<FamilyMember> path;
  final List<FamilyMember> via;
  final int? degrees;

  /// "Father's brother's son" / Hindi equivalent, and each hop on its own.
  final String chain;
  final String chainHindi;
  final List<KinshipPart> chainParts;
  final bool connected;
}

/// How person B is related to person A (A's view of B), plus kinship path.
RelationshipFindResult findRelationshipBetween(
  List<FamilyMember> members,
  List<Map<String, dynamic>> relationships,
  String? fromId,
  String? toId,
) {
  final from = (fromId ?? '').trim();
  final to = (toId ?? '').trim();
  if (from.isEmpty || to.isEmpty) {
    return const RelationshipFindResult(
      ok: false,
      reason: 'Select both people.',
    );
  }
  if (from == to) {
    return const RelationshipFindResult(
      ok: false,
      reason: 'Pick two different people.',
    );
  }

  final byId = <String, FamilyMember>{
    for (final m in members)
      if (m.id.isNotEmpty) m.id: m,
  };
  if (!byId.containsKey(from) || !byId.containsKey(to)) {
    return const RelationshipFindResult(
      ok: false,
      reason: 'Member not found in this family.',
    );
  }

  final maps = members.map(_memberToMap).toList();
  final kin = describeKinship(maps, _kinLookup(maps, relationships), from, to);

  // fall back to the layout's own label only when no path joins the two
  final label =
      kin?.english ??
      rolesRelativeToFocus(members, relationships, from)[to] ??
      'Relative';
  final english = englishRelationLabel(label);
  final hindi = kin != null ? kin.hindi : formatRelationTitle(label).hindi;

  final pathIds = kin?.pathIds ?? const <String>[];
  final path = pathIds.map((id) => byId[id]).whereType<FamilyMember>().toList();
  final via = path.length > 2
      ? path.sublist(1, path.length - 1)
      : const <FamilyMember>[];
  final degrees = kin != null ? pathIds.length - 1 : null;

  return RelationshipFindResult(
    ok: true,
    label: english,
    title: english,
    english: english,
    hindi: hindi,
    from: byId[from],
    to: byId[to],
    path: path,
    via: via,
    degrees: degrees,
    chain: kin?.chain ?? '',
    chainHindi: kin?.chainHindi ?? '',
    chainParts: kin?.chainParts ?? const [],
    connected: kin != null,
  );
}
