import 'dart:io';

import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';

/// Center-crops [sourcePath] to [aspectRatio] (width/height) and writes a JPEG
/// to a temp file. Returns the output path.
Future<String> cropImageToAspect({
  required String sourcePath,
  required double aspectRatio,
}) async {
  if (aspectRatio <= 0) {
    throw ArgumentError.value(aspectRatio, 'aspectRatio', 'must be > 0');
  }
  final bytes = await File(sourcePath).readAsBytes();
  final decoded = img.decodeImage(bytes);
  if (decoded == null) {
    throw Exception('Could not read image');
  }

  final w = decoded.width;
  final h = decoded.height;
  late int cropW;
  late int cropH;
  late int x;
  late int y;

  if (w / h > aspectRatio) {
    cropH = h;
    cropW = (h * aspectRatio).round().clamp(1, w);
    x = ((w - cropW) / 2).round();
    y = 0;
  } else {
    cropW = w;
    cropH = (w / aspectRatio).round().clamp(1, h);
    x = 0;
    y = ((h - cropH) / 2).round();
  }

  final cropped = img.copyCrop(
    decoded,
    x: x,
    y: y,
    width: cropW,
    height: cropH,
  );
  final jpeg = img.encodeJpg(cropped, quality: 85);
  final dir = await getTemporaryDirectory();
  final out = File(
    '${dir.path}/banner_crop_${DateTime.now().millisecondsSinceEpoch}.jpg',
  );
  await out.writeAsBytes(jpeg, flush: true);
  return out.path;
}
