import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:pica_comic/network/download.dart';
import 'package:file_selector/file_selector.dart';
import 'package:image_gallery_saver/image_gallery_saver.dart';
import 'package:pica_comic/components/components.dart';
import 'package:pica_comic/foundation/log.dart';
import 'package:pica_comic/tools/file_type.dart';
import 'package:pica_comic/tools/io_tools.dart';
import 'package:pica_comic/tools/translations.dart';
import 'package:share_plus/share_plus.dart';

import '../foundation/app.dart';

///保存图片
void saveImage(File file) async {
  var data = await file.readAsBytes();
  var type = detectFileType(data);
  var fileName = file.name;
  if (!fileName.contains('.')) {
    fileName += type.ext;
  }
  if (App.isAndroid || App.isIOS) {
    await ImageGallerySaver.saveImage(
      data,
      quality: 100,
      name: fileName,
    );
    showToast(message: "已保存".tl);
  } else if (App.isDesktop) {
    try {
      final String? path =
          (await getSaveLocation(suggestedName: fileName))?.path;
      if (path != null) {
        final mimeType = type.mime;
        final XFile xFile =
            XFile.fromData(data, mimeType: mimeType, name: fileName);
        await xFile.saveTo(path);
      }
    } catch (e, s) {
      LogManager.addLog(LogLevel.error, "Save Image", "$e\n$s");
    }
  }
}

Future<String> persistentCurrentImage(File file) async {
  final root = DownloadManager().path;
  if (root == null) throw StateError('漫画下载目录尚未初始化');
  final bytes = await file.readAsBytes();
  final type = detectFileType(bytes);
  if (!type.mime.startsWith('image/')) throw const FormatException('无法识别图片格式');
  final name = '${sha256.convert(bytes)}${type.ext}';
  final dir = Directory('$root/图片收藏');
  await dir.create(recursive: true);
  final target = File('${dir.path}/$name');
  if (!await target.exists()) {
    final temporary =
        File('${target.path}.${DateTime.now().microsecondsSinceEpoch}.tmp');
    try {
      await temporary.writeAsBytes(bytes, flush: true);
      if (!await target.exists()) await temporary.rename(target.path);
    } finally {
      if (await temporary.exists()) await temporary.delete();
    }
  }
  return '图片收藏/$name';
}

void shareImage(File file) {
  Share.shareXFiles([XFile(file.path)]);
}
