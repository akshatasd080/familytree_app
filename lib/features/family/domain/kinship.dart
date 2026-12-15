// Names any relationship from the path between two people (English + Hindi).
// Port of web `kinship.js`.
// `kinOf(id)` must return { parents, children, spouses, siblings }.

import 'ego_tree.dart' show MemberMap;

typedef KinLookup = Map<String, List<MemberMap>> Function(String id);

class KinshipPart {
  const KinshipPart({required this.en, required this.hi});
  final String en;
  final String hi;
}

class KinshipResult {
  const KinshipResult({
    required this.english,
    required this.hindi,
    required this.chain,
    required this.chainHindi,
    required this.chainParts,
    required this.pathIds,
  });

  final String english;
  final String hindi;
  final String chain;
  final String chainHindi;
  final List<KinshipPart> chainParts;
  final List<String> pathIds;
}

class _Step {
  const _Step(this.type, this.id);
  final String type; // U | D | S | B
  final String id;
}

class _Line {
  const _Line(this.up, this.down);
  final List<String?> up;
  final List<String> down;
  int get u => up.length;
  int get d => down.length;
}

class _Named {
  const _Named(this.english, this.hindi, [this.kind = '']);
  final String english;
  final String hindi;
  final String kind;
}

class _Word {
  const _Word(this.en, this.hi, this.f);
  final String en;
  final String hi;
  final bool f;
}

Map<String, dynamic> _info(MemberMap? m) {
  final raw = m?['profileInfo'] ?? m?['profile_info'];
  if (raw is Map) return Map<String, dynamic>.from(raw);
  return const {};
}

bool _has(Object? v) => v != null && v.toString().isNotEmpty;

String _rawSex(MemberMap? m) {
  final info = _info(m);
  Object? pickFirst(List<Object?> values) {
    for (final v in values) {
      if (_has(v)) return v;
    }
    return null;
  }

  final g =
      (pickFirst([m?['gender'], m?['sex'], info['gender'], info['sex']]) ?? '')
          .toString()
          .trim()
          .toLowerCase();
  if (const ['male', 'm', 'पुरुष'].contains(g)) return 'm';
  if (const ['female', 'f', 'महिला'].contains(g)) return 'f';
  return '';
}

int? _born(MemberMap? m) {
  final info = _info(m);
  Object? raw;
  for (final v in [
    m?['dob'],
    m?['dateOfBirth'],
    info['dob'],
    info['dateOfBirth'],
  ]) {
    if (_has(v)) {
      raw = v;
      break;
    }
  }
  if (raw == null) return null;
  final t = DateTime.tryParse(raw.toString().trim());
  return t?.millisecondsSinceEpoch;
}

/// Is `b` younger than `a`? null when a date is missing.
bool? _youngerThan(String b, String a, MemberMap? Function(String) member) {
  final x = _born(member(b));
  final y = _born(member(a));
  return (x != null && y != null) ? x > y : null;
}

String _pick(String s, String m, String f, [String? n]) => s == 'm'
    ? m
    : (s == 'f' ? f : ((n != null && n.isNotEmpty) ? n : '$m / $f'));

List<_Step>? _findSteps(
  KinLookup kinOf,
  String from,
  String to,
  bool viaMarriage,
) {
  const cost = {'U': 10, 'D': 10, 'B': 15, 'S': 11};
  final best = <String, ({int cost, List<_Step> steps})>{
    from: (cost: 0, steps: const <_Step>[]),
  };
  final todo = <String>{from};
  while (todo.isNotEmpty) {
    String? id;
    for (final x in todo) {
      if (id == null || best[x]!.cost < best[id]!.cost) id = x;
    }
    todo.remove(id);
    if (id == to) break;
    final kin = kinOf(id!);
    final current = best[id]!;
    final last = current.steps.isEmpty ? null : current.steps.last.type;
    final groups = <(String, List<MemberMap>)>[
      ('U', kin['parents'] ?? const []),
      ('D', kin['children'] ?? const []),
      ('S', viaMarriage ? (kin['spouses'] ?? const []) : const []),
      ('B', kin['siblings'] ?? const []),
    ];
    for (final (type, list) in groups) {
      // blood-only search: a line goes up, maybe across one sibling hop,
      // then only down
      if (!viaMarriage &&
          ((last == 'D' && type != 'D') || (last == 'B' && type != 'D'))) {
        continue;
      }
      for (final person in list) {
        final next = (person['id'] ?? '').toString();
        if (next.isEmpty || next == id) continue;
        final nextCost = current.cost + cost[type]!;
        final known = best[next];
        if (known == null || nextCost < known.cost) {
          best[next] = (
            cost: nextCost,
            steps: [...current.steps, _Step(type, next)],
          );
          todo.add(next);
        }
      }
    }
  }
  return best[to]?.steps;
}

/// A blood line goes up to a shared ancestor and then down.
_Line? _bloodLine(List<_Step> steps) {
  final up = <String?>[];
  final down = <String>[];
  for (final step in steps) {
    if (step.type == 'U') {
      if (down.isNotEmpty) return null;
      up.add(step.id);
    } else if (step.type == 'D') {
      down.add(step.id);
    } else if (step.type == 'B') {
      if (down.isNotEmpty) return null;
      up.add(null);
      down.add(step.id);
    } else {
      return null;
    }
  }
  return _Line(up, down);
}

String _greats(int n) => n <= 0 ? '' : (n > 3 ? '${n}x great-' : 'great-' * n);

String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

// Ancestor `level` generations up, always as a real relation.
String _ancestorHindi(int level, List<String> upSex, String s) {
  if (level < 2) return _pick(s, 'पिता', 'माँ', 'माता-पिता');
  if (level > 3) {
    final first = _ancestorHindi(3, upSex, upSex.length > 2 ? upSex[2] : '');
    final rest = _ancestorHindi(
      level - 3,
      upSex.length > 3 ? upSex.sublist(3) : const <String>[],
      s,
    );
    return '$first ${s == 'f'
        ? 'की'
        : s == 'm'
        ? 'के'
        : 'के / की'} $rest';
  }
  final side = upSex.isNotEmpty ? upSex[0] : '';
  final base = side == 'f'
      ? _pick(s, 'नाना', 'नानी')
      : side == 'm'
      ? _pick(s, 'दादा', 'दादी')
      : _pick(s, 'दादा / नाना', 'दादी / नानी');
  return level == 2 ? base : 'पर${base.replaceAll(' / ', ' / पर')}';
}

// Descendant `level` generations down, always as a real relation.
String _descendantHindi(int level, List<String> downSex, String s) {
  if (level < 2) return _pick(s, 'बेटा', 'बेटी', 'संतान');
  if (level > 3) {
    final first = _descendantHindi(
      3,
      downSex,
      downSex.length > 2 ? downSex[2] : '',
    );
    final rest = _descendantHindi(
      level - 3,
      downSex.length > 3 ? downSex.sublist(3) : const <String>[],
      s,
    );
    final possessor = RegExp(r'^\S+ा$').hasMatch(first)
        ? '${first.substring(0, first.length - 1)}े'
        : first;
    return '$possessor ${s == 'f'
        ? 'की'
        : s == 'm'
        ? 'का'
        : 'का / की'} $rest';
  }
  final base = (downSex.isNotEmpty && downSex[0] == 'f')
      ? _pick(s, 'नाती', 'नातिन')
      : _pick(s, 'पोता', 'पोती');
  return level == 2 ? base : 'पर${base.replaceAll(' / ', ' / पर')}';
}

String _swapEnding(String type, String s) =>
    type.replaceFirst(RegExp(r'ा$'), s == 'f' ? 'ी' : 'े');

// first-cousin word by the sex of the two siblings the cousins come from
String _cousinWord(String mine, String theirs, String s) {
  var type = '';
  if (mine == 'm') type = _pick(theirs, 'चचेरा', 'फुफेरा', ' ').trim();
  if (mine == 'f') type = _pick(theirs, 'ममेरा', 'मौसेरा', ' ').trim();
  type = _swapEnding(type, s);
  final word = _pick(s, 'भाई', 'बहन', 'भाई / बहन');
  return type.isNotEmpty ? '$type $word' : word;
}

String _at(List<String> l, int i) => i >= 0 && i < l.length ? l[i] : '';

_Named _nameBlood(
  _Line line,
  String? me,
  String target,
  String Function(String?) sex,
  MemberMap? Function(String) member,
) {
  final u = line.u;
  final d = line.d;
  final up = line.up;
  final down = line.down;
  final s = sex(target);
  final upSex = [for (final id in up) id != null ? sex(id) : ''];
  final downSex = [for (final id in down) sex(id)];
  final side = u > 0 ? upSex[0] : ''; // 'm' = through father, 'f' = mother
  final gen = u - d;
  _Named res(String english, String hindi, String kind) =>
      _Named(_cap(english), hindi, kind);

  if (d == 0) {
    if (u == 1) {
      return res(
        _pick(s, 'father', 'mother', 'parent'),
        _pick(s, 'पिता', 'माँ', 'माता-पिता'),
        'parent',
      );
    }
    final english =
        _greats(u - 2) + _pick(s, 'grandfather', 'grandmother', 'grandparent');
    return res(
      english,
      _ancestorHindi(u, upSex, s),
      u == 2 ? 'grandparent' : 'ancestor',
    );
  }
  if (u == 0) {
    if (d == 1) {
      return res(
        _pick(s, 'son', 'daughter', 'child'),
        _pick(s, 'बेटा', 'बेटी', 'संतान'),
        'child',
      );
    }
    final english =
        _greats(d - 2) + _pick(s, 'grandson', 'granddaughter', 'grandchild');
    return res(
      english,
      _descendantHindi(d, downSex, s),
      d == 2 ? 'grandchild' : 'descendant',
    );
  }

  // English
  String english;
  if (u == 1 && d == 1) {
    english = _pick(s, 'brother', 'sister', 'sibling');
  } else if (d == 1) {
    english = _greats(u - 2) + _pick(s, 'uncle', 'aunt', 'uncle / aunt');
  } else if (u == 1) {
    english = _greats(d - 2) + _pick(s, 'nephew', 'niece', 'nephew / niece');
  } else if (gen == 0) {
    english = 'cousin';
  } else if (gen == 1) {
    // "removed" cousins are shown as the relation they really are
    english = _pick(s, 'uncle', 'aunt', 'uncle / aunt');
  } else if (gen == -1) {
    english = _pick(s, 'nephew', 'niece', 'nephew / niece');
  } else if (gen >= 2) {
    final elderSex = _at(upSex, gen - 1);
    english =
        "${_greats(gen - 2) + _pick(elderSex, 'grandfather', 'grandmother', 'grandparent')}'s cousin";
  } else {
    final n = -gen;
    final kid = n == 1
        ? _pick(s, 'son', 'daughter', 'child')
        : _greats(n - 2) + _pick(s, 'grandson', 'granddaughter', 'grandchild');
    english = "cousin's $kid";
  }

  // Hindi follows the generation
  if (gen == 0) {
    if (u == 1) {
      return res(english, _pick(s, 'भाई', 'बहन', 'भाई-बहन'), 'sibling');
    }
    var type = '';
    if (u == 2) {
      final theirs = sex(down[0]);
      if (side == 'm') type = _pick(theirs, 'चचेरा', 'फुफेरा', ' ').trim();
      if (side == 'f') type = _pick(theirs, 'ममेरा', 'मौसेरा', ' ').trim();
      if (s == 'f') type = type.replaceFirst(RegExp(r'ा$'), 'ी');
    }
    final word = _pick(s, 'भाई', 'बहन', 'भाई / बहन');
    return res(english, type.isNotEmpty ? '$type $word' : word, 'peer');
  }
  if (gen == 1) {
    final elder = down.last; // the relative one generation above me
    var male = 'चाचा / मामा';
    var female = 'बुआ / मौसी';
    if (side == 'm') {
      final mine = up[0] == null ? null : _born(member(up[0]!));
      final theirs = _born(member(elder));
      male = (mine != null && theirs != null)
          ? (theirs < mine ? 'ताऊ' : 'चाचा')
          : 'ताऊ / चाचा';
      female = 'बुआ';
    } else if (side == 'f') {
      male = 'मामा';
      female = 'मौसी';
    }
    return res(english, _pick(s, male, female), 'uncle');
  }
  if (gen == -1) {
    final peer = down[u - 1]; // the relative of my generation they descend from
    final through = sex(peer);
    final hindi = through == 'f'
        ? _pick(s, 'भांजा', 'भांजी')
        : through == 'm'
        ? _pick(s, 'भतीजा', 'भतीजी')
        : _pick(s, 'भतीजा / भांजा', 'भतीजी / भांजी');
    return res(english, hindi, 'nephew');
  }
  if (gen >= 2) {
    // brother / sister of a grandparent or older
    if (d == 1) {
      final ancestor = _ancestorHindi(u - 1, upSex, _at(upSex, u - 2));
      return res(
        english,
        '$ancestor ${_pick(s, 'के भाई', 'की बहन', 'के भाई-बहन')}',
        'ancestor-sibling',
      );
    }
    // a cousin of my own grandparent (or older)
    final elder = _ancestorHindi(gen, upSex, _at(upSex, gen - 1));
    final cousin = _cousinWord(_at(upSex, gen), downSex[0], s);
    return res(english, '$elder ${s == 'f' ? 'की' : 'के'} $cousin', 'relative');
  }
  // brother / sister's grandchildren and below: "bhai ka pota"
  if (u == 1) {
    final sibling = downSex[0] == 'f'
        ? 'बहन'
        : downSex[0] == 'm'
        ? 'भाई'
        : 'भाई-बहन';
    final youngest = _descendantHindi(d - 1, downSex.sublist(1), s);
    return res(
      english,
      '$sibling ${s == 'f'
          ? 'की'
          : s == 'm'
          ? 'का'
          : 'का / की'} $youngest',
      'nephew-line',
    );
  }
  // a descendant of my cousin: "chachere bhai ka beta"
  final cousin = _cousinWord(upSex[0], downSex[0], downSex[u - 1]);
  final youngest = _descendantHindi(-gen, downSex.sublist(u), s);
  return res(
    english,
    '$cousin ${s == 'f'
        ? 'की'
        : s == 'm'
        ? 'का'
        : 'का / की'} $youngest',
    'relative',
  );
}

class _Chain {
  const _Chain(this.english, this.hindi, this.parts);
  final String english;
  final String hindi;
  final List<KinshipPart> parts;
}

// Full chain, e.g. "Father's brother's son" / "पिता के भाई के बेटे".
_Chain _chainOf(
  List<_Step> steps,
  String Function(String?) sex,
  MemberMap? Function(String) member,
) {
  _Word stepWord(_Step step) {
    final s = sex(step.id);
    switch (step.type) {
      case 'U':
        return _Word(
          _pick(s, 'father', 'mother', 'parent'),
          _pick(s, 'पिता', 'माँ', 'माता-पिता'),
          s == 'f',
        );
      case 'D':
        return _Word(
          _pick(s, 'son', 'daughter', 'child'),
          _pick(s, 'बेटा', 'बेटी', 'बच्चा'),
          s == 'f',
        );
      case 'B':
        return _Word(
          _pick(s, 'brother', 'sister', 'sibling'),
          _pick(s, 'भाई', 'बहन', 'भाई-बहन'),
          s == 'f',
        );
      default:
        return _Word(
          _pick(s, 'husband', 'wife', 'spouse'),
          _pick(s, 'पति', 'पत्नी', 'जीवनसाथी'),
          s == 'f',
        );
    }
  }

  // one run of blood steps -> a single named relation
  List<_Word> segment(List<_Step> seg) {
    if (seg.length == 1) return [stepWord(seg[0])];
    final line = _bloodLine(seg);
    if (line == null) return seg.map(stepWord).toList();
    final last = seg.last.id;
    final named = _nameBlood(line, null, last, sex, member);
    return [_Word(named.english.toLowerCase(), named.hindi, sex(last) == 'f')];
  }

  final words = <_Word>[];
  var i = 0;
  while (i < steps.length) {
    if (steps[i].type == 'S') {
      words.add(stepWord(steps[i]));
      i += 1;
      continue;
    }
    final ups = <_Step>[];
    final downs = <_Step>[];
    _Step? sib;
    while (i < steps.length && steps[i].type == 'U') {
      ups.add(steps[i++]);
    }
    if (i < steps.length && steps[i].type == 'B') sib = steps[i++];
    while (i < steps.length && steps[i].type == 'D') {
      downs.add(steps[i++]);
    }

    List<List<_Step>> segs;
    if (ups.isEmpty && sib != null) {
      segs = [
        [sib, ...downs],
      ];
    } else if (ups.isNotEmpty && sib == null && downs.isNotEmpty) {
      segs = [
        [...ups, ...downs],
      ];
    } else {
      segs = [
        [...ups, ?sib],
        downs,
      ];
    }
    for (final seg in segs.where((s) => s.isNotEmpty)) {
      words.addAll(segment(seg));
    }
  }

  // grammar: bete ke bete -> pote; "dada ke", "chacha ke" stay the same
  final obliqueRe = RegExp(r'(बेटा|बच्चा|पोता|भतीजा|भांजा|साला)(?= |$)');
  String oblique(String w) => w.replaceFirstMapped(obliqueRe, (m) {
    final t = m.group(0)!;
    return '${t.substring(0, t.length - 1)}े';
  });
  final hindiParts = <String>[];
  for (var k = 0; k < words.length; k++) {
    final w = words[k];
    if (k == words.length - 1) {
      hindiParts.add(w.hi);
      continue;
    }
    final next = words[k + 1];
    final of = next.f ? 'की' : (k + 1 == words.length - 1 ? 'का' : 'के');
    hindiParts.add('${oblique(w.hi)} $of');
  }
  return _Chain(
    _cap(words.map((w) => w.en).join("'s ")),
    hindiParts.join(' '),
    [for (final w in words) KinshipPart(en: _cap(w.en), hi: w.hi)],
  );
}

final _cousinPrefix = RegExp(r'^(चचेर|फुफेर|ममेर|मौसेर)\S*');

// "चचेरे" prefix for a first-cousin type relative; g = gender of the word that follows
String _kinAdj(_Named x, String g) {
  final t = _cousinPrefix.firstMatch(x.hindi)?.group(0) ?? '';
  if (t.isNotEmpty) {
    final trimmed = t.replaceFirst(RegExp(r'[ाीे]$'), '');
    return '$trimmed${g == 'f' ? 'ी' : 'े'} ';
  }
  return '';
}

_Named? _nameByMarriage(
  List<_Step> steps,
  String from,
  String Function(String?) sex,
  MemberMap? Function(String) member,
) {
  final types = steps.map((x) => x.type).join();
  final target = steps.last.id;
  final s = sex(target);
  _Named res(String english, String hindi) => _Named(_cap(english), hindi);

  // my child's spouse's parent
  if (types == 'DSU') {
    return res(
      _pick(s, "child's father-in-law", "child's mother-in-law"),
      _pick(s, 'समधी', 'समधन'),
    );
  }

  final lead = types.startsWith('S');
  final tail = types.length > 1 && types.endsWith('S');
  final core = steps.sublist(
    lead ? 1 : 0,
    tail ? steps.length - 1 : steps.length,
  );
  if (core.isEmpty) {
    return res(
      _pick(s, 'husband', 'wife', 'spouse'),
      _pick(s, 'पति', 'पत्नी', 'जीवनसाथी'),
    );
  }
  final line = _bloodLine(core);
  if (line == null) return null;

  final base = lead ? steps[0].id : from;
  final relative = core.last.id;
  final x = _nameBlood(line, base, relative, sex, member);
  final xs = sex(relative);
  bool isKind(String kind) => x.kind == kind;

  if (lead && tail) {
    final spouse = sex(steps[0].id);
    if (!isKind('sibling') && !isKind('peer')) return null;
    final adj = _kinAdj(x, s);
    final y = _youngerThan(relative, steps[0].id, member);
    String en(String fallback) => isKind('peer')
        ? "${_pick(spouse, "husband's", "wife's")} ${x.english.toLowerCase()}'s ${_pick(s, 'husband', 'wife')}"
        : fallback;
    if (spouse == 'f') {
      return xs == 'f'
          ? res(en("wife's sister's husband"), '${adj}साढ़ू')
          : res(en("wife's brother's wife"), '${adj}सलहज');
    }
    if (spouse == 'm') {
      if (xs != 'm') {
        return res(en("husband's sister's husband"), '${adj}ननदोई');
      }
      return res(
        en("husband's brother's wife"),
        adj + (y == null ? 'जेठानी / देवरानी' : (y ? 'देवरानी' : 'जेठानी')),
      );
    }
    return null;
  }

  if (lead) {
    final spouse = sex(base);
    if (isKind('parent')) {
      return res(
        _pick(s, 'father-in-law', 'mother-in-law', 'parent-in-law'),
        _pick(s, 'ससुर', 'सास'),
      );
    }
    if (isKind('sibling')) {
      final y = _youngerThan(relative, base, member);
      final devar = y == null ? 'जेठ / देवर' : (y ? 'देवर' : 'जेठ');
      final hindi = spouse == 'f'
          ? _pick(s, 'साला', 'साली')
          : spouse == 'm'
          ? _pick(s, devar, 'ननद')
          : '';
      return hindi.isNotEmpty
          ? res(
              _pick(s, 'brother-in-law', 'sister-in-law', 'sibling-in-law'),
              hindi,
            )
          : null;
    }
    if (isKind('child')) {
      return res(
        _pick(s, 'stepson', 'stepdaughter', 'stepchild'),
        _pick(s, 'सौतेला बेटा', 'सौतेली बेटी'),
      );
    }
    // my husband's / wife's cousin
    if (isKind('peer') && spouse.isNotEmpty) {
      final t = _cousinPrefix.firstMatch(x.hindi)?.group(0) ?? '';
      final adj = t.isNotEmpty
          ? '${t.replaceFirst(RegExp(r'[ाीे]$'), '')}${xs == 'f' ? 'ी' : 'े'} '
          : '';
      final y = _youngerThan(relative, steps[0].id, member);
      final word = spouse == 'm'
          ? (xs == 'f'
                ? 'ननद'
                : y == null
                ? 'जेठ / देवर'
                : (y ? 'देवर' : 'जेठ'))
          : (xs == 'f' ? 'साली' : 'साला');
      return res(
        "${_pick(spouse, "husband's", "wife's", "spouse's")} ${x.english.toLowerCase()}",
        adj + word,
      );
    }
    final whose = spouse == 'f'
        ? 'पत्नी के'
        : spouse == 'm'
        ? 'पति के'
        : 'जीवनसाथी के';
    return res(
      "${_pick(spouse, "husband's", "wife's", "spouse's")} ${x.english.toLowerCase()}",
      '$whose ${x.hindi}',
    );
  }

  // they are married to my blood relative
  if (isKind('parent')) {
    return res(
      _pick(s, 'stepfather', 'stepmother', 'step-parent'),
      _pick(s, 'सौतेले पिता', 'सौतेली माँ'),
    );
  }
  if (isKind('child')) {
    return res(
      _pick(s, 'son-in-law', 'daughter-in-law', 'child-in-law'),
      _pick(s, 'दामाद', 'बहू'),
    );
  }
  // elder brother's wife -> bhabhi, younger brother's wife -> bahu
  final wifeWord = (_youngerThan(relative, base, member) ?? false)
      ? 'बहू'
      : 'भाभी';
  if (isKind('sibling')) {
    return res(
      _pick(s, 'brother-in-law', 'sister-in-law', 'sibling-in-law'),
      _pick(s, 'जीजा', wifeWord),
    );
  }
  if (isKind('peer')) {
    final word = _pick(s, 'जीजा', wifeWord);
    final t = _cousinPrefix.firstMatch(x.hindi)?.group(0) ?? '';
    final adj = t.isNotEmpty
        ? '${t.replaceFirst(RegExp(r'[ाीे]$'), '')}${s == 'f' ? 'ी' : 'े'} '
        : '';
    return res('${x.english}-in-law', adj + word);
  }
  if (isKind('nephew')) {
    return res('${x.english}-in-law', _pick(s, 'दामाद', 'बहू'));
  }
  if (isKind('uncle')) {
    const wife = {
      'ताऊ': 'ताई',
      'चाचा': 'चाची',
      'ताऊ / चाचा': 'ताई / चाची',
      'मामा': 'मामी',
    };
    const husband = {'बुआ': 'फूफा', 'मौसी': 'मौसा'};
    final hindi = s == 'f' ? wife[x.hindi] : husband[x.hindi];
    if (hindi != null && hindi.isNotEmpty) {
      return res('${_pick(s, 'uncle', 'aunt')} (by marriage)', hindi);
    }
  }
  return res(
    "${x.english}'s ${_pick(s, 'husband', 'wife', 'spouse')}",
    '${x.hindi} ${_pick(s, 'के पति', 'की पत्नी', 'के जीवनसाथी')}',
  );
}

/// Two people who share a child count as spouses, even when no spouse link
/// was saved.
KinLookup _withCoParents(KinLookup kinOf) {
  final cache = <String, Map<String, List<MemberMap>>>{};
  return (id) {
    final key = id;
    return cache.putIfAbsent(key, () {
      final kin = kinOf(id);
      final spouses = <String, MemberMap>{
        for (final p in kin['spouses'] ?? const <MemberMap>[])
          (p['id'] ?? '').toString(): p,
      };
      for (final child in kin['children'] ?? const <MemberMap>[]) {
        final cid = (child['id'] ?? '').toString();
        for (final parent in kinOf(cid)['parents'] ?? const <MemberMap>[]) {
          final pid = (parent['id'] ?? '').toString();
          if (pid != key && !spouses.containsKey(pid)) spouses[pid] = parent;
        }
      }
      return {...kin, 'spouses': spouses.values.toList()};
    });
  };
}

KinshipResult? describeKinship(
  List<MemberMap> members,
  KinLookup rawKinOf,
  String fromId,
  String toId,
) {
  final kinOf = _withCoParents(rawKinOf);
  final from = fromId;
  final to = toId;
  final byId = <String, MemberMap>{
    for (final m in members) (m['id'] ?? '').toString(): m,
  };
  MemberMap? member(String id) => byId[id];
  String sex(String? id) {
    final own = _rawSex(id == null ? null : member(id));
    if (own.isNotEmpty || id == null || id.isEmpty) return own;
    // not recorded: take the opposite of a spouse's
    for (final partner in kinOf(id)['spouses'] ?? const <MemberMap>[]) {
      final pid = (partner['id'] ?? '').toString();
      final other = _rawSex(member(pid) ?? partner);
      if (other.isNotEmpty) return other == 'm' ? 'f' : 'm';
    }
    return '';
  }

  // a blood line always wins over a path through a marriage
  final steps =
      _findSteps(kinOf, from, to, false) ?? _findSteps(kinOf, from, to, true);
  if (steps == null || steps.isEmpty) return null;

  final line = _bloodLine(steps);
  final chain = _chainOf(steps, sex, member);
  final named = line != null
      ? _nameBlood(line, from, to, sex, member)
      : _nameByMarriage(steps, from, sex, member);

  // never show a long "X's Y's Z's ..." sentence: past 3 hops use a short
  // name and hide the chain card
  final longChain = chain.parts.length > 3;
  return KinshipResult(
    english: named?.english ?? (longChain ? 'Relative' : chain.english),
    hindi: named?.hindi ?? (longChain ? 'रिश्तेदार' : chain.hindi),
    chain: longChain ? '' : chain.english,
    chainHindi: longChain ? '' : chain.hindi,
    chainParts: longChain ? const [] : chain.parts,
    pathIds: [from, ...steps.map((x) => x.id)],
  );
}
