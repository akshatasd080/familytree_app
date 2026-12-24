import '../../../core/utils/media_url.dart';

const int kMaxMediaPhotos = 10;

List<String> mediaFilePaths(Map<String, dynamic> item) {
  final raw = item['filePaths'] ?? item['file_paths'];
  final paths = <String>[];
  if (raw is List) {
    for (final value in raw) {
      final path = value?.toString().trim() ?? '';
      if (path.isNotEmpty) paths.add(path);
    }
  } else if (raw is String && raw.trim().isNotEmpty) {
    paths.add(raw.trim());
  }
  if (paths.isEmpty) {
    final single = (item['url'] ??
            item['image'] ??
            item['path'] ??
            item['file_path'] ??
            item['filePath'] ??
            item['thumbnailUrl'])
        ?.toString()
        .trim();
    if (single != null && single.isNotEmpty) paths.add(single);
  }
  return paths;
}

List<String> mediaImageUrls(Map<String, dynamic> item) {
  return mediaFilePaths(item)
      .map(mediaUrl)
      .whereType<String>()
      .where((url) => url.isNotEmpty)
      .toList();
}

String? mediaFirstImageUrl(Map<String, dynamic> item) {
  final urls = mediaImageUrls(item);
  return urls.isEmpty ? null : urls.first;
}

List<Map<String, dynamic>> flattenMediaPhotos(
  Iterable<Map<String, dynamic>> posts,
) {
  final photos = <Map<String, dynamic>>[];
  for (final item in posts) {
    final mime = (item['mimeType'] ?? item['mime_type'] ?? 'image/').toString();
    if (mime.isNotEmpty && !mime.startsWith('image')) continue;
    final paths = mediaFilePaths(item);
    for (var i = 0; i < paths.length; i++) {
      photos.add({
        ...item,
        'id': '${item['id']}-$i',
        'filePath': paths[i],
        'file_path': paths[i],
      });
    }
  }
  return photos;
}
