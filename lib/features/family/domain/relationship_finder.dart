import '../data/models/family_models.dart';
import 'ego_tree.dart' show MemberMap;
import 'family_graph_layout.dart';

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

String? hindiForRelation(String? label) =>
    _hindi[_normalizeLabel(label)];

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
      node['id'].toString():
          (node['treeRole']?.toString().trim().isNotEmpty == true)
              ? node['treeRole'].toString()
              : 'Relative',
  };
}

Map<String, Set<String>> _buildAdjacency(
  List<FamilyMember> members,
  List<Map<String, dynamic>> relationships,
  String focusId,
) {
  final maps = members.map(_memberToMap).toList();
  final layout = buildFamilyLayout(maps, relationships, focusId, focusId);
  final adj = <String, Set<String>>{};

  void link(String a, String b) {
    if (a.isEmpty || b.isEmpty || a == b) return;
    adj.putIfAbsent(a, () => <String>{}).add(b);
    adj.putIfAbsent(b, () => <String>{}).add(a);
  }

  for (final m in members) {
    final id = m.id;
    if (id.isEmpty) continue;
    adj.putIfAbsent(id, () => <String>{});
    final kin = layout.kinOf(id);
    for (final group in [
      kin['parents'] ?? const <MemberMap>[],
      kin['children'] ?? const <MemberMap>[],
      kin['spouses'] ?? const <MemberMap>[],
      kin['siblings'] ?? const <MemberMap>[],
    ]) {
      for (final person in group) {
        link(id, person['id'].toString());
      }
    }
  }

  for (final edge in relationships) {
    final type = (edge['type'] ?? edge['relationship_type'] ?? '')
        .toString()
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r"['’]"), '')
        .replaceAll(RegExp(r'[\s-]+'), '_');
    if (type != 'brother' && type != 'sister') continue;
    link(
      (edge['source'] ?? '').toString(),
      (edge['target'] ?? '').toString(),
    );
  }

  return adj;
}

List<String>? _shortestPath(
  Map<String, Set<String>> adj,
  String fromId,
  String toId,
) {
  final start = fromId;
  final goal = toId;
  if (start.isEmpty || goal.isEmpty) return null;
  if (start == goal) return [start];
  if (!adj.containsKey(start) || !adj.containsKey(goal)) return null;

  final queue = <String>[start];
  final prev = <String, String?>{start: null};

  while (queue.isNotEmpty) {
    final current = queue.removeAt(0);
    if (current == goal) break;
    for (final next in adj[current] ?? const <String>{}) {
      if (prev.containsKey(next)) continue;
      prev[next] = current;
      queue.add(next);
    }
  }

  if (!prev.containsKey(goal)) return null;
  final path = <String>[];
  String? cursor = goal;
  while (cursor != null) {
    path.add(cursor);
    cursor = prev[cursor];
  }
  return path.reversed.toList();
}

class RelationshipFindResult {
  const RelationshipFindResult({
    required this.ok,
    this.reason,
    this.label,
    this.title,
    this.hindi,
    this.from,
    this.to,
    this.path = const [],
    this.via = const [],
    this.degrees,
    this.connected = false,
  });

  final bool ok;
  final String? reason;
  final String? label;
  final String? title;
  final String? hindi;
  final FamilyMember? from;
  final FamilyMember? to;
  final List<FamilyMember> path;
  final List<FamilyMember> via;
  final int? degrees;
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

  final roles = rolesRelativeToFocus(members, relationships, from);
  final label = roles[to] ?? 'Relative';
  final titled = formatRelationTitle(label);

  final adj = _buildAdjacency(members, relationships, from);
  final pathIds = _shortestPath(adj, from, to);
  final path = (pathIds ?? const <String>[])
      .map((id) => byId[id])
      .whereType<FamilyMember>()
      .toList();
  final via = path.length > 2 ? path.sublist(1, path.length - 1) : const <FamilyMember>[];
  final degrees =
      pathIds == null ? null : (pathIds.length - 1).clamp(0, 1000);

  return RelationshipFindResult(
    ok: true,
    label: englishRelationLabel(label),
    title: titled.title,
    hindi: titled.hindi,
    from: byId[from],
    to: byId[to],
    path: path,
    via: via,
    degrees: degrees,
    connected: pathIds != null && pathIds.length >= 2,
  );
}
