import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../data/family_api_service.dart';

/// Merge helpers matching web `useFamilyChatLive.js`.
bool sameChatMessages(
  List<Map<String, dynamic>> a,
  List<Map<String, dynamic>> b,
) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if ('${a[i]['id']}' != '${b[i]['id']}') return false;
    if (a[i]['body'] != b[i]['body']) return false;
    if ((a[i]['isRead'] == true) != (b[i]['isRead'] == true)) return false;
  }
  return true;
}

List<Map<String, dynamic>> mergeChatMessages(
  List<Map<String, dynamic>> prev,
  List<Map<String, dynamic>> next,
) {
  if (sameChatMessages(prev, next)) return prev;
  if (prev.length > next.length) {
    final prefix = next.asMap().entries.every(
          (e) => '${e.value['id']}' == '${prev[e.key]['id']}',
        );
    if (prefix) return prev;
  }
  return next;
}

/// Polls 1:1 chat and/or room messages every [interval] (web default 2.5s).
class FamilyChatLivePoller {
  FamilyChatLivePoller({
    required this.api,
    required this.familyId,
    this.interval = const Duration(milliseconds: 2500),
  });

  final FamilyApiService api;
  final String familyId;
  final Duration interval;

  String? peerUserId;
  String? roomId;
  bool enabled = true;
  bool pause = false;

  void Function(List<Map<String, dynamic>> Function(List<Map<String, dynamic>>))?
      onMessages;
  void Function(List<Map<String, dynamic>> Function(List<Map<String, dynamic>>))?
      onRoomMessages;
  void Function(List<Map<String, dynamic>>)? onConversations;

  Timer? _timer;
  bool _cancelled = false;
  bool _tickRunning = false;

  void start() {
    stop();
    _cancelled = false;
    _tick();
    _timer = Timer.periodic(interval, (_) => _tick());
  }

  void stop() {
    _cancelled = true;
    _timer?.cancel();
    _timer = null;
  }

  Future<void> _tick() async {
    if (_cancelled || !enabled || pause || _tickRunning) return;
    if (familyId.isEmpty) return;
    _tickRunning = true;
    try {
      final peer = peerUserId;
      final room = roomId;
      final tasks = <Future<void>>[];

      if (peer != null && peer.isNotEmpty && onMessages != null) {
        tasks.add(() async {
          try {
            final res = await api.listFamilyChatMessages(familyId, peer);
            if (_cancelled || peerUserId != peer) return;
            final data = res.data;
            List list = const [];
            if (data is Map && data['messages'] is List) {
              list = data['messages'] as List;
            }
            final next = list
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList();
            onMessages!((prev) => mergeChatMessages(prev, next));
          } catch (e) {
            if (kDebugMode) debugPrint('chat live poll messages: $e');
          }
        }());
      }

      if (room != null && room.isNotEmpty && onRoomMessages != null) {
        tasks.add(() async {
          try {
            final res = await api.listFamilyRoomMessages(familyId, room);
            if (_cancelled || roomId != room) return;
            final data = res.data;
            List list = const [];
            if (data is Map && data['messages'] is List) {
              list = data['messages'] as List;
            }
            final next = list
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList();
            onRoomMessages!((prev) => mergeChatMessages(prev, next));
          } catch (e) {
            if (kDebugMode) debugPrint('chat live poll room: $e');
          }
        }());
      }

      if (onConversations != null) {
        tasks.add(() async {
          try {
            final res = await api.listFamilyChatConversations(familyId);
            if (_cancelled) return;
            final data = res.data;
            List list = const [];
            if (data is Map && data['conversations'] is List) {
              list = data['conversations'] as List;
            }
            onConversations!(
              list
                  .whereType<Map>()
                  .map((e) => Map<String, dynamic>.from(e))
                  .toList(),
            );
          } catch (e) {
            if (kDebugMode) debugPrint('chat live poll conversations: $e');
          }
        }());
      }

      if (tasks.isNotEmpty) await Future.wait(tasks);
    } finally {
      _tickRunning = false;
    }
  }
}
