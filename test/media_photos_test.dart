import 'package:familytree_app/core/utils/media_url.dart';
import 'package:familytree_app/features/family/domain/media_photos.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('reads every photo and falls back to the first file path', () {
    expect(
      mediaFilePaths({
        'filePaths': ['family/media/a.jpg', 'family/media/b.jpg'],
        'filePath': 'family/media/a.jpg',
      }),
      ['family/media/a.jpg', 'family/media/b.jpg'],
    );
    expect(
      mediaFilePaths({'filePath': 'family/media/old.jpg'}),
      ['family/media/old.jpg'],
    );
    expect(mediaFilePaths({'caption': 'hello'}), isEmpty);
  });

  test('builds upload urls for multi-photo and legacy posts', () {
    final urls = mediaImageUrls({
      'filePaths': ['family/media/a.jpg', 'family/media/b.jpg'],
    });
    expect(urls, [
      mediaUrl('family/media/a.jpg'),
      mediaUrl('family/media/b.jpg'),
    ]);
    expect(
      mediaFirstImageUrl({'file_path': 'family/media/old.jpg'}),
      mediaUrl('family/media/old.jpg'),
    );
  });

  test('flattens each photo into the tree gallery', () {
    final photos = flattenMediaPhotos([
      {
        'id': 'post-1',
        'mimeType': 'image/jpeg',
        'filePaths': ['family/media/a.jpg', 'family/media/b.jpg'],
      },
      {
        'id': 'post-2',
        'mimeType': 'image/png',
        'filePath': 'family/media/old.png',
      },
      {
        'id': 'post-3',
        'caption': 'feeling happy',
      },
    ]);
    expect(photos.map((e) => e['id']), ['post-1-0', 'post-1-1', 'post-2-0']);
    expect(photos.map((e) => e['filePath']), [
      'family/media/a.jpg',
      'family/media/b.jpg',
      'family/media/old.png',
    ]);
  });
}
