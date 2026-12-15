import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

/// Compact image-only preview for a profile photo
/// (matches web `AvatarPreviewDialog.jsx`).
Future<void> showAvatarPreview(
  BuildContext context, {
  required String? src,
  String? name,
}) {
  final url = (src ?? '').trim();
  if (url.isEmpty) return Future.value();
  final title = (name ?? '').trim().isEmpty ? 'Profile photo' : name!.trim();
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black54,
    builder: (ctx) {
      final size = MediaQuery.sizeOf(ctx);
      final width = size.width * 0.88 < 320 ? size.width * 0.88 : 320.0;
      final maxImage = size.height * 0.62 < 420 ? size.height * 0.62 : 420.0;
      return Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        child: Center(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Container(
              width: width,
              color: const Color(0xFF0F172A),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Stack(
                    children: [
                      Container(
                        color: const Color(0xFF020617),
                        constraints: BoxConstraints(
                          minHeight: 200,
                          maxHeight: maxImage,
                        ),
                        width: double.infinity,
                        alignment: Alignment.center,
                        child: CachedNetworkImage(
                          imageUrl: url,
                          fit: BoxFit.contain,
                          width: double.infinity,
                          placeholder: (_, __) => const Padding(
                            padding: EdgeInsets.all(48),
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white54,
                            ),
                          ),
                          errorWidget: (_, __, ___) => const Padding(
                            padding: EdgeInsets.all(48),
                            child: Icon(
                              Icons.broken_image_outlined,
                              color: Colors.white54,
                              size: 36,
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        right: 8,
                        top: 8,
                        child: Material(
                          color: Colors.black.withValues(alpha: 0.55),
                          shape: const CircleBorder(),
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: () => Navigator.of(ctx).pop(),
                            child: const Padding(
                              padding: EdgeInsets.all(5),
                              child: Icon(
                                Icons.close,
                                size: 16,
                                color: Colors.white,
                                semanticLabel: 'Close preview',
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        const Text(
                          'PROFILE PHOTO',
                          style: TextStyle(
                            color: Color(0xFF94A3B8),
                            fontSize: 10,
                            fontWeight: FontWeight.w500,
                            letterSpacing: 0.6,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// Wraps [child] so tapping it opens the photo preview when [src] is set.
class AvatarPreviewTap extends StatelessWidget {
  const AvatarPreviewTap({
    super.key,
    required this.src,
    required this.name,
    required this.child,
  });

  final String? src;
  final String? name;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final has = (src ?? '').trim().isNotEmpty;
    if (!has) return child;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => showAvatarPreview(context, src: src, name: name),
      child: child,
    );
  }
}
