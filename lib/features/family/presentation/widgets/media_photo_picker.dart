import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../app/theme.dart';
import '../../../../core/network/api_exception.dart';
import '../../../../core/utils/upload_limits.dart';
import '../../domain/media_photos.dart';

Future<List<String>?> pickAdditionalMediaPhotos(
  BuildContext context, {
  required int alreadySelected,
}) async {
  final remaining = kMaxMediaPhotos - alreadySelected;
  if (remaining <= 0) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('You can share up to $kMaxMediaPhotos photos at a time'),
      ),
    );
    return null;
  }
  final files = await ImagePicker().pickMultiImage(
    imageQuality: 85,
    limit: remaining,
  );
  if (!context.mounted) return null;
  if (files.isEmpty) return null;
  if (files.length > remaining) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('You can share up to $kMaxMediaPhotos photos at a time'),
      ),
    );
    return null;
  }
  final accepted = <String>[];
  for (final file in files) {
    try {
      await assertUploadFile(
        file.path,
        maxBytes: kMaxMediaBytes,
        allowedExt: kImageUploadExts,
      );
      accepted.add(file.path);
    } on ApiException catch (e) {
      if (!context.mounted) return null;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
      return null;
    }
  }
  return accepted;
}

class MediaPhotoPicker extends StatelessWidget {
  const MediaPhotoPicker({
    super.key,
    required this.paths,
    required this.onAdd,
    required this.onRemove,
    this.emptyLabel = 'Tap to choose photos (optional)',
  });

  final List<String> paths;
  final VoidCallback onAdd;
  final ValueChanged<int> onRemove;
  final String emptyLabel;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppTheme.forest.withValues(alpha: 0.06),
      borderRadius: BorderRadius.circular(14),
      child: Ink(
        width: double.infinity,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: AppTheme.forest.withValues(alpha: 0.22),
          ),
        ),
        child: paths.isEmpty
            ? InkWell(
                onTap: onAdd,
                borderRadius: BorderRadius.circular(14),
                child: SizedBox(
                  height: 140,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.add_photo_alternate_outlined,
                        size: 32,
                        color: AppTheme.forest,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        emptyLabel,
                        style: AppTheme.body(
                          weight: FontWeight.w700,
                          color: AppTheme.forest,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Up to $kMaxMediaPhotos photos',
                        style: AppTheme.body(size: 12, color: AppTheme.muted),
                      ),
                    ],
                  ),
                ),
              )
            : Padding(
                padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      height: 88,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: paths.length +
                            (paths.length < kMaxMediaPhotos ? 1 : 0),
                        separatorBuilder: (_, _) => const SizedBox(width: 8),
                        itemBuilder: (_, i) {
                          if (i == paths.length) {
                            return InkWell(
                              onTap: onAdd,
                              borderRadius: BorderRadius.circular(12),
                              child: Container(
                                width: 72,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: AppTheme.forest.withValues(alpha: 0.28),
                                  ),
                                ),
                                child: Icon(
                                  Icons.add_rounded,
                                  color: AppTheme.forest,
                                ),
                              ),
                            );
                          }
                          return Stack(
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(12),
                                child: Image.file(
                                  File(paths[i]),
                                  width: 72,
                                  height: 88,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, _, _) => ColoredBox(
                                    color: AppTheme.softFill,
                                    child: Icon(
                                      Icons.broken_image_outlined,
                                      color: AppTheme.muted,
                                    ),
                                  ),
                                ),
                              ),
                              Positioned(
                                top: 4,
                                right: 4,
                                child: InkWell(
                                  onTap: () => onRemove(i),
                                  child: Container(
                                    width: 22,
                                    height: 22,
                                    decoration: const BoxDecoration(
                                      color: Colors.black54,
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(
                                      Icons.close,
                                      size: 14,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '${paths.length} photo${paths.length == 1 ? '' : 's'} selected',
                      style: AppTheme.body(
                        size: 12,
                        weight: FontWeight.w700,
                        color: AppTheme.forest,
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}
