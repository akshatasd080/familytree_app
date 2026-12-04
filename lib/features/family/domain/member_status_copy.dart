import '../../../core/network/api_exception.dart';

/// Copy + helpers for soft-remove / reactivate (Family Hub Remove Member API).
class MemberStatusCopy {
  MemberStatusCopy._();

  static String deactivateTitle(String name) => 'Remove $name from the family?';

  static String deactivateBody(String name) =>
      '$name will leave the tree, be unlinked from everyone, and no longer '
      'appear in chats, rooms, media, or events. They stay under Members as '
      'Inactive and can be activated later (old links are not restored '
      'automatically).';

  static String activateTitle(String name) => 'Activate $name?';

  static const activateBody =
      'They can sign in again. Old relationships, media, chats, and events '
      'are not restored automatically — re-link relationships if needed.';

  static String treeRemoveTitle() => 'Remove from tree';

  static String treeRemoveBody(String name) =>
      'Deactivate $name? They leave the active tree and are unlinked from '
      'everyone. They no longer appear in chats, rooms, media, or events. '
      'Only admins can do this. They stay in Members as Inactive and can be '
      'activated again later (links are not restored automatically).';

  static String successMessage(
    dynamic data, {
    required bool nextActive,
    required String name,
  }) {
    if (data is Map) {
      final msg = data['message']?.toString().trim();
      if (msg != null && msg.isNotEmpty) return msg;
    }
    return nextActive
        ? '$name is active again and can sign in.'
        : '$name was removed from the tree and unlinked from everyone. '
            'They no longer appear in chats, rooms, or media.';
  }

  /// Friendlier chat errors when peer was soft-removed (404 / inactive).
  static String chatPeerError(Object error) {
    if (error is ApiException) {
      final status = error.statusCode;
      final msg = error.message.toLowerCase();
      if (status == 404 ||
          msg.contains('inactive') ||
          msg.contains('not found') ||
          msg.contains('no longer')) {
        return 'This member is no longer available in family chat.';
      }
      return error.message;
    }
    final raw = error.toString().toLowerCase();
    if (raw.contains('404') ||
        raw.contains('inactive') ||
        raw.contains('not found')) {
      return 'This member is no longer available in family chat.';
    }
    return error.toString();
  }
}
