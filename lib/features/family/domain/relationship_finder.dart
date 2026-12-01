import '../data/models/family_models.dart';
import 'ego_tree.dart' show MemberMap;
import 'family_graph_layout.dart';

const _hindi = <String, ({String roman, String hi})>{
  'you': (roman: 'Aap', hi: 'आप'),
  'father': (roman: 'Papa', hi: 'पापा'),
  'mother': (roman: 'Maa', hi: 'माँ'),
  'parent': (roman: 'Parent', hi: 'अभिभावक'),
  'son': (roman: 'Beta', hi: 'बेटा'),
  'daughter': (roman: 'Beti', hi: 'बेटी'),
  'child': (roman: 'Child', hi: 'बच्चा'),
  'brother': (roman: 'Bhai', hi: 'भाई'),
  'sister': (roman: 'Behen', hi: 'बहन'),
  'sibling': (roman: 'Sibling', hi: 'भाई-बहन'),
  'husband': (roman: 'Pati', hi: 'पति'),
  'wife': (roman: 'Patni', hi: 'पत्नी'),
  'spouse': (roman: 'Spouse', hi: 'जीवनसाथी'),
  'grandfather': (roman: 'Dada / Nana', hi: 'दादा / नाना'),
  'grandmother': (roman: 'Dadi / Nani', hi: 'दादी / नानी'),
  'grandparent': (roman: 'Grandparent', hi: 'दादा-दादी'),
  'grandson': (roman: 'Pota / Nawasa', hi: 'पोता / नवासा'),
  'granddaughter': (roman: 'Poti / Nawasi', hi: 'पोती / नवासी'),
  'grandchild': (roman: 'Grandchild', hi: 'पोता-पोती'),
  'uncle': (roman: 'Chacha / Mama', hi: 'चाचा / मामा'),
  'aunt': (roman: 'Bua / Mami', hi: 'बुआ / मामी'),
  'uncle / aunt': (roman: 'Uncle / Aunt', hi: 'चाचा / बुआ'),
  'nephew': (roman: 'Bhatija', hi: 'भतीजा'),
  'niece': (roman: 'Bhatiji', hi: 'भतीजी'),
  'nephew / niece': (roman: 'Nephew / Niece', hi: 'भतीजा / भतीजी'),
  'cousin': (roman: 'Cousin', hi: 'चचेरा भाई / चचेरी बहन'),
  'cousin-in-law': (roman: 'Cousin-in-law', hi: 'साला / साली'),
  'brother-in-law': (roman: 'Brother-in-law', hi: 'साला / जीजा'),
  'sister-in-law': (roman: 'Sister-in-law', hi: 'साली / भाभी'),
  'sibling-in-law': (roman: 'Sibling-in-law', hi: 'साला / साली'),
  'father-in-law': (roman: 'Father-in-law', hi: 'ससुर'),
  'mother-in-law': (roman: 'Mother-in-law', hi: 'सास'),
  'parent-in-law': (roman: 'Parent-in-law', hi: 'ससुर / सास'),
  'son-in-law': (roman: 'Son-in-law', hi: 'दामाद'),
  'daughter-in-law': (roman: 'Daughter-in-law', hi: 'बहू'),
  'child-in-law': (roman: 'Child-in-law', hi: 'दामाद / बहू'),
  'great-grandfather': (roman: 'Great-grandfather', hi: 'परदादा'),
  'great-grandmother': (roman: 'Great-grandmother', hi: 'परदादी'),
  'great-grandparent': (roman: 'Great-grandparent', hi: 'परदादा / परदादी'),
  'great-uncle': (roman: 'Great-uncle', hi: 'ताऊ / मामा'),
  'great-aunt': (roman: 'Great-aunt', hi: 'ताई / बुआ'),
  'great-uncle / aunt': (roman: 'Great-uncle / aunt', hi: 'ताऊ / ताई'),
  'relative': (roman: 'Relative', hi: 'रिश्तेदार'),
};

String _normalizeLabel(String? label) => (label ?? '')
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'[–—]'), '-');

({String roman, String hi})? hindiForRelation(String? label) =>
    _hindi[_normalizeLabel(label)];

({String title, String hindi, String roman}) formatRelationTitle(String? label) {
  final base = (label ?? 'Relative').trim().isEmpty
      ? 'Relative'
      : (label ?? 'Relative').trim();
  final hi = hindiForRelation(base);
  // English title only — match web relationshipFinder.js (no "Brother (Bhai)").
  if (hi == null) {
    return (title: base, hindi: '', roman: '');
  }
  return (
    title: base,
    hindi: hi.hi,
    roman: '',
  );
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
    this.roman,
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
  final String? roman;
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
    label: label,
    title: titled.title,
    hindi: titled.hindi,
    roman: titled.roman,
    from: byId[from],
    to: byId[to],
    path: path,
    via: via,
    degrees: degrees,
    connected: pathIds != null && pathIds.length >= 2,
  );
}
