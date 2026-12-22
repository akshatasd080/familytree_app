import 'package:flutter/material.dart';

import '../../../../app/theme.dart';
import '../../../../core/utils/media_url.dart';

/// Selectable family row used when searching to send a join request.
class FamilySearchResultCard extends StatelessWidget {
  const FamilySearchResultCard({
    super.key,
    required this.family,
    required this.selected,
    this.onTap,
  });

  final Map<String, dynamic> family;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final name = (family['name'] ?? '').toString().trim();
    final id = (family['id'] ?? '').toString().trim();
    final count = family['memberCount'] ?? family['member_count'];
    final avatar = mediaUrl(
      (family['avatar'] ?? family['logo'] ?? family['familyAvatar'])
          ?.toString(),
    );
    final countText = _memberCountLabel(count);

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: selected ? AppTheme.unreadFill : AppTheme.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: selected ? AppTheme.forest : AppTheme.border,
            width: selected ? 2 : 1,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 12, 10),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 22,
                  backgroundColor: AppTheme.emerald100,
                  backgroundImage:
                      avatar == null ? null : NetworkImage(avatar),
                  onBackgroundImageError: avatar == null ? null : (_, _) {},
                  child: avatar == null
                      ? Icon(Icons.park_rounded, color: AppTheme.forest)
                      : null,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name.isEmpty ? 'Family' : name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTheme.body(weight: FontWeight.w800),
                      ),
                      if (id.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          'ID: $id',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTheme.body(
                            size: 11,
                            color: AppTheme.muted,
                          ),
                        ),
                      ],
                      if (countText != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          countText,
                          style: AppTheme.body(
                            size: 12,
                            color: AppTheme.muted,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  selected
                      ? Icons.check_circle_rounded
                      : Icons.radio_button_unchecked,
                  color: selected ? AppTheme.forest : AppTheme.muted,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String? _memberCountLabel(Object? count) {
    if (count == null) return null;
    final raw = count.toString().trim();
    if (raw.isEmpty) return null;
    final n = count is num ? count.toInt() : int.tryParse(raw);
    if (n == null) return '$raw members';
    return n == 1 ? '1 member' : '$n members';
  }
}
