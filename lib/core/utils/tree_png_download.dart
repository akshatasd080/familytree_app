import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

const _pngDownloadChannel = MethodChannel(
  'com.imt.familytree_app/png_download',
);

/// Saves a family-tree PNG to a user-visible location (Downloads / Photos).
///
/// Returns a short location label such as `Downloads` or `Photos`.
Future<String> saveTreePng({
  required Uint8List bytes,
  required String fileName,
}) async {
  if (kIsWeb) {
    throw Exception('Download is not supported on web');
  }

  final name = _safePngName(fileName);

  if (Platform.isAndroid || Platform.isIOS) {
    final dir = await getTemporaryDirectory();
    final file = File(p.join(dir.path, name));
    await file.writeAsBytes(bytes, flush: true);
    try {
      final location = await _pngDownloadChannel.invokeMethod<String>(
        'savePng',
        {'path': file.path, 'name': name},
      );
      if (location != null && location.isNotEmpty) return location;
      return Platform.isIOS ? 'Photos' : 'Downloads';
    } on PlatformException catch (e) {
      throw Exception(e.message ?? 'Could not download the family tree');
    } finally {
      try {
        if (await file.exists()) await file.delete();
      } catch (_) {}
    }
  }

  final downloads =
      await getDownloadsDirectory() ?? await getApplicationDocumentsDirectory();
  if (!await downloads.exists()) {
    await downloads.create(recursive: true);
  }
  final dest = await _uniqueFile(downloads, name);
  await dest.writeAsBytes(bytes, flush: true);
  return dest.path;
}

String _safePngName(String fileName) {
  var name = fileName.replaceAll(RegExp(r'[^\w\- .]+'), '').trim();
  if (name.isEmpty) name = 'family-tree';
  if (!name.toLowerCase().endsWith('.png')) name = '$name.png';
  return name;
}

Future<File> _uniqueFile(Directory dir, String name) async {
  final stem = name.toLowerCase().endsWith('.png')
      ? name.substring(0, name.length - 4)
      : name;
  var candidate = File(p.join(dir.path, name));
  var i = 1;
  while (await candidate.exists()) {
    candidate = File(p.join(dir.path, '$stem-$i.png'));
    i++;
  }
  return candidate;
}
