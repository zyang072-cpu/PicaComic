import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pica_comic/network/download.dart';
import 'package:pica_comic/tools/save_image.dart';

void main() {
  test('image favorite is persisted in the current comic download directory', () async {
    final root = await Directory.systemTemp.createTemp('pica-image-favorite-');
    final old = DownloadManager().path;
    addTearDown(() async {
      DownloadManager().path = old;
      await root.delete(recursive: true);
    });
    DownloadManager().path = root.path;
    final source = File('${root.path}/source.png');
    final bytes = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+XjJkAAAAASUVORK5CYII=');
    await source.writeAsBytes(bytes);
    final saved = await persistentCurrentImage(source);
    expect(saved, startsWith('图片收藏/'));
    expect(saved, endsWith('.png'));
    expect(await File('${root.path}/$saved').readAsBytes(), bytes);
    expect(await persistentCurrentImage(source), saved);
  });
}
