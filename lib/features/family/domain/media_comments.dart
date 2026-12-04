import 'package:flutter/material.dart';

import '../../../app/theme.dart';

/// Helpers for family media comment threads (API: parentId / replyTo).
String? mediaCommentParentId(Map<String, dynamic> c) {
  final v = c['parentId'] ?? c['parent_id'];
  if (v == null) return null;
  final s = v.toString().trim();
  return s.isEmpty ? null : s;
}

String mediaCommentAuthorName(Map<String, dynamic> c) {
  final author = c['author'] is Map
      ? Map<String, dynamic>.from(c['author'] as Map)
      : null;
  final user = c['user'] is Map
      ? Map<String, dynamic>.from(c['user'] as Map)
      : null;
  final name = (c['authorName'] ??
          c['userName'] ??
          c['name'] ??
          author?['name'] ??
          user?['name'] ??
          '')
      .toString()
      .trim();
  return name.isEmpty ? 'Family member' : name;
}

String? mediaCommentAuthorId(Map<String, dynamic> c) {
  final author = c['author'] is Map
      ? Map<String, dynamic>.from(c['author'] as Map)
      : null;
  final user = c['user'] is Map
      ? Map<String, dynamic>.from(c['user'] as Map)
      : null;
  final id = (c['userId'] ??
          c['user_id'] ??
          author?['id'] ??
          user?['id'] ??
          '')
      .toString()
      .trim();
  return id.isEmpty ? null : id;
}

String mediaCommentBody(Map<String, dynamic> c) =>
    (c['body'] ?? c['text'] ?? c['comment'] ?? '').toString().trim();

String? mediaCommentReplyToName(Map<String, dynamic> c) {
  final reply = c['replyTo'] ?? c['reply_to'];
  if (reply is Map) {
    final n = (reply['name'] ?? '').toString().trim();
    if (n.isNotEmpty) return n;
  }
  final body = mediaCommentBody(c);
  final m = RegExp(r'^@([^\s]+)').firstMatch(body);
  return m?.group(1);
}

/// Roots first; each followed by its replies (1-level).
List<Map<String, dynamic>> mediaCommentThreadOrder(
  List<Map<String, dynamic>> comments,
) {
  final roots = <Map<String, dynamic>>[];
  final byParent = <String, List<Map<String, dynamic>>>{};
  for (final c in comments) {
    final parent = mediaCommentParentId(c);
    if (parent == null) {
      roots.add(c);
    } else {
      byParent.putIfAbsent(parent, () => []).add(c);
    }
  }
  // Orphan replies (parent missing) still show as roots.
  for (final entry in byParent.entries) {
    final parentExists = roots.any((r) => (r['id'] ?? '').toString() == entry.key);
    if (!parentExists) roots.addAll(entry.value);
  }
  final out = <Map<String, dynamic>>[];
  for (final root in roots) {
    out.add(root);
    final id = (root['id'] ?? '').toString();
    if (id.isEmpty) continue;
    out.addAll(byParent[id] ?? const []);
  }
  return out;
}

bool canDeleteMediaComment({
  required Map<String, dynamic> comment,
  required String? myUserId,
  required bool isFamilyCreator,
}) {
  if (isFamilyCreator) return true;
  final authorId = mediaCommentAuthorId(comment);
  return myUserId != null &&
      myUserId.isNotEmpty &&
      authorId != null &&
      authorId == myUserId;
}

/// Body with leading `@Name` highlighted.
InlineSpan mediaCommentBodySpan(String body, {TextStyle? base}) {
  final style = base ?? AppTheme.body(size: 13);
  final m = RegExp(r'^@([^\s]+)(\s*)').firstMatch(body);
  if (m == null) {
    return TextSpan(text: body, style: style);
  }
  final mention = m.group(0)!;
  final rest = body.substring(mention.length);
  return TextSpan(
    style: style,
    children: [
      TextSpan(
        text: mention.trimRight(),
        style: style.copyWith(
          color: const Color(0xFF0369A1),
          fontWeight: FontWeight.w800,
        ),
      ),
      if (mention.endsWith(' ') || mention.endsWith('\t'))
        const TextSpan(text: ' '),
      TextSpan(text: rest),
    ],
  );
}
