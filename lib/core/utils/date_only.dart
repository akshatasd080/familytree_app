/// Date-only helpers that avoid shifting UTC midnight into the previous local day.
String? formatDateOnly(dynamic raw) {
  if (raw == null) return null;
  final s = raw.toString().trim();
  if (s.isEmpty) return null;

  // Prefer the yyyy-MM-dd portion from ISO strings before any timezone shift.
  final isoDate = RegExp(r'^(\d{4}-\d{2}-\d{2})').firstMatch(s);
  if (isoDate != null && (s.contains('T') || s.contains('Z') || s.contains('+'))) {
    return isoDate.group(1);
  }
  if (isoDate != null && s.length >= 10) {
    return isoDate.group(1);
  }

  final dt = DateTime.tryParse(s);
  if (dt == null) return null;
  // Never format UTC midnight via local DateTime — keep calendar date as UTC.
  final base = dt.isUtc ? dt : DateTime.utc(dt.year, dt.month, dt.day);
  final y = base.year.toString().padLeft(4, '0');
  final m = base.month.toString().padLeft(2, '0');
  final d = base.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

DateTime? parseDateOnly(dynamic raw) {
  final formatted = formatDateOnly(raw);
  if (formatted == null) return null;
  return DateTime.tryParse(formatted);
}
