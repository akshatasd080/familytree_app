import '../../../core/network/api_exception.dart';

/// Copy + helpers for deactivate / reactivate / delete (Family Hub APIs).
class MemberStatusCopy {
  MemberStatusCopy._();

  static String deactivateTitle(String name) => 'Deactivate $name?';

  static const deactivateBody =
      'They will stay in Members as Inactive and cannot sign in until you '
      'activate them again. They are not removed from the family.';

  static String activateTitle(String name) => 'Activate $name?';

  static const activateBody =
      'They will become Active again and can sign in to this family.';

  static String treeRemoveTitle() => 'Remove from tree';

  static String treeRemoveBody(String name) =>
      'Remove $name? They will be completely removed from this family '
      '(tree and Members), unlinked from everyone, and hidden from chats, '
      'rooms, and media. Their login stays active so they can create their '
      'own family or join another. This cannot be undone.';

  static String deleteTitle(String name) => 'Delete $name from family?';

  static const deleteBody =
      'They will be completely removed from this family (Members and tree), '
      'unlinked from everyone, and hidden from chats, rooms, and media. Their '
      'login stays active so they can create their own family or join another. '
      'This cannot be undone.';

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
        ? '$name is Active again and can sign in to this family.'
        : '$name is now Inactive. They stay in Members but cannot sign in until activated again.';
  }

  static String deleteSuccessMessage(dynamic data, {required String name}) {
    if (data is Map) {
      final msg = data['message']?.toString().trim();
      if (msg != null && msg.isNotEmpty) return msg;
    }
    return '$name was removed from this family. They can create or join another family.';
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
