import 'dart:io';

import '../network/api_exception.dart';

/// Upload size limits matching web clients.
const int kMaxMediaBytes = 8 * 1024 * 1024;
const int kMaxAvatarBytes = 2 * 1024 * 1024;
const int kMaxNoticeBytes = 5 * 1024 * 1024;
const int kMaxJoinPhotoBytes = 2 * 1024 * 1024;
const int kMaxFamilyBannerBytes = 3 * 1024 * 1024;

const List<String> kImageUploadExts = [
  'jpg',
  'jpeg',
  'png',
  'webp',
  'gif',
];

String? fileExtension(String path) {
  final name = path.split(RegExp(r'[\\/]')).last;
  final dot = name.lastIndexOf('.');
  if (dot < 0 || dot == name.length - 1) return null;
  return name.substring(dot + 1).toLowerCase();
}

bool isAllowedImageExt(String path, {List<String>? allowedExt}) {
  final ext = fileExtension(path);
  if (ext == null) return false;
  final allowed = (allowedExt ?? kImageUploadExts)
      .map((e) => e.toLowerCase())
      .toList();
  return allowed.contains(ext);
}

Future<void> assertUploadFile(
  String path, {
  required int maxBytes,
  List<String>? allowedExt,
}) async {
  final file = File(path);
  if (!await file.exists()) {
    throw ApiException(message: 'File not found');
  }
  final size = await file.length();
  if (size > maxBytes) {
    final mb = maxBytes / (1024 * 1024);
    final label = mb == mb.roundToDouble()
        ? mb.toInt().toString()
        : mb.toStringAsFixed(1);
    throw ApiException(message: 'Image must be under $label MB');
  }
  if (allowedExt != null && allowedExt.isNotEmpty) {
    if (!isAllowedImageExt(path, allowedExt: allowedExt)) {
      throw ApiException(
        message:
            'Unsupported image type. Use ${allowedExt.map((e) => e.toUpperCase()).join(', ')}',
      );
    }
  }
}
