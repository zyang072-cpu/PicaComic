import 'dart:io';
import 'package:archive/archive_io.dart' hide ZLibDecoder;
import 'package:path/path.dart' as p;

class PreparedLocalComic {
  PreparedLocalComic(this.directory, this.chapters, this.size);
  final String directory;
  final List<String> chapters;
  final double size;
}

/// Copies only comic images into the download layout. Source files are read-only.
class LocalComicImporter {
  static const extensions = {
    'jpg',
    'jpeg',
    'png',
    'webp',
    'gif',
    'bmp',
    'avif'
  };
  static const maxFiles = 50000;
  static const maxBytes = 4 * 1024 * 1024 * 1024;
  static const maxImageBytes = 128 * 1024 * 1024;

  static bool isImage(String name) => extensions
      .contains(p.extension(name).replaceFirst('.', '').toLowerCase());

  static int naturalCompare(String a, String b) {
    final pattern = RegExp(r'\d+|\D+');
    final left =
        pattern.allMatches(a.toLowerCase()).map((m) => m.group(0)!).toList();
    final right =
        pattern.allMatches(b.toLowerCase()).map((m) => m.group(0)!).toList();
    for (var i = 0; i < left.length && i < right.length; i++) {
      final x = left[i], y = right[i];
      int result;
      if (RegExp(r'^\d+$').hasMatch(x) && RegExp(r'^\d+$').hasMatch(y)) {
        final nx = x.replaceFirst(RegExp(r'^0+(?=\d)'), '');
        final ny = y.replaceFirst(RegExp(r'^0+(?=\d)'), '');
        result = nx.length.compareTo(ny.length);
        if (result == 0) result = nx.compareTo(ny);
      } else {
        result = x.compareTo(y);
      }
      if (result != 0) return result;
    }
    final result = left.length.compareTo(right.length);
    return result != 0 ? result : a.compareTo(b);
  }

  static String safeArchivePath(String name) {
    final normalized = name.replaceAll('\\', '/');
    if (normalized.isEmpty ||
        normalized.startsWith('/') ||
        normalized.contains(':') ||
        normalized.contains('\x00') ||
        normalized.split('/').any((s) => s == '..')) {
      throw const FormatException('压缩包包含无效路径');
    }
    return normalized;
  }

  static bool _visible(String name) => name
      .replaceAll('\\', '/')
      .split('/')
      .every((s) => !s.startsWith('.') && s != '__MACOSX');

  static Future<PreparedLocalComic> fromArchive(
      String source, String library) async {
    final file = File(source);
    if (await file.length() > 2 * 1024 * 1024 * 1024) {
      throw const FormatException('单个压缩包不能超过 2 GB');
    }
    final workspace = await Directory(library).createTemp('.comic-import-');
    final input = InputFileStream(source);
    try {
      final directory = ZipDirectory.read(input);
      var total = 0;
      if (directory.fileHeaders.length > maxFiles) {
        throw const FormatException('压缩包文件数量过多');
      }
      for (final entry in directory.fileHeaders) {
        safeArchivePath(entry.filename);
        final mode = (entry.externalFileAttributes ?? 0) >> 16;
        if (mode & 0xF000 == 0xA000) {
          throw const FormatException('不支持压缩包中的符号链接');
        }
        if (entry.generalPurposeBitFlag & 1 != 0) {
          throw const FormatException('不支持加密压缩包');
        }
        total += entry.uncompressedSize ?? 0;
        if (total > maxBytes || (entry.uncompressedSize ?? 0) > maxImageBytes) {
          throw const FormatException('压缩包解压后过大');
        }
      }
      final extracted =
          await Directory(p.join(workspace.path, 'source')).create();
      for (final entry in directory.fileHeaders) {
        if (entry.filename.endsWith('/') ||
            !_visible(entry.filename) ||
            !isImage(entry.filename)) continue;
        if (entry.compressionMethod != 0 && entry.compressionMethod != 8) {
          throw const FormatException('不支持此 ZIP 压缩算法，请使用普通 ZIP 或 CBZ');
        }
        final destination =
            File(p.join(extracted.path, safeArchivePath(entry.filename)));
        if (await destination.exists()) {
          throw const FormatException('压缩包包含重复文件');
        }
        await destination.parent.create(recursive: true);
        final output = OutputFileStream(destination.path);
        try {
          final sink =
              _CheckedImageSink(output, entry.uncompressedSize!, entry.crc32!);
          final decoder = entry.compressionMethod == 8
              ? ZLibDecoder(raw: true).startChunkedConversion(sink)
              : sink;
          final raw = entry.file!.rawContent!;
          while (!raw.isEOS) {
            decoder
                .add(raw.readBytes(raw.length.clamp(0, 65536)).toUint8List());
          }
          decoder.close();
        } finally {
          await output.close();
        }
      }
      final result = await _copy(extracted.path, workspace);
      await extracted.delete(recursive: true);
      return result;
    } catch (_) {
      await workspace.delete(recursive: true);
      rethrow;
    } finally {
      input.close();
    }
  }

  static Future<PreparedLocalComic> fromDirectory(
      String source, String library) async {
    final sourcePath = await Directory(source).resolveSymbolicLinks();
    final libraryPath = await Directory(library).resolveSymbolicLinks();
    if (p.equals(sourcePath, libraryPath) ||
        p.isWithin(sourcePath, libraryPath)) {
      throw const FormatException('请选择单本漫画文件夹，不要选择整个下载目录');
    }
    final workspace = await Directory(library).createTemp('.comic-import-');
    try {
      return await _copy(sourcePath, workspace);
    } catch (_) {
      await workspace.delete(recursive: true);
      rethrow;
    }
  }

  static Future<PreparedLocalComic> _copy(
      String source, Directory workspace) async {
    final files = <File>[];
    var total = 0;
    await for (final entry
        in Directory(source).list(recursive: true, followLinks: false)) {
      final relative = p.relative(entry.path, from: source);
      if (entry is Link) throw const FormatException('不支持漫画目录中的符号链接');
      if (entry is! File || !_visible(relative) || !isImage(relative)) continue;
      final size = await entry.length();
      if (size == 0 || size > maxImageBytes) {
        throw const FormatException('漫画图片为空或过大');
      }
      files.add(entry);
      total += size;
      if (files.length > maxFiles || total > maxBytes) {
        throw const FormatException('漫画文件数量或大小超过限制');
      }
    }
    files.sort((a, b) => naturalCompare(
        p.relative(a.path, from: source), p.relative(b.path, from: source)));
    final covers = files
        .where(
            (f) => p.basenameWithoutExtension(f.path).toLowerCase() == 'cover')
        .toList();
    final pages = files.where((f) => !covers.contains(f)).toList();
    if (pages.isEmpty) throw const FormatException('没有找到漫画图片');
    final groups = <String, List<File>>{};
    for (final file in pages) {
      final folder = p.dirname(p.relative(file.path, from: source));
      (groups[folder] ??= []).add(file);
    }
    final chapters = <String>[];
    final output = await Directory(p.join(workspace.path, 'comic')).create();
    var bytes = 0;
    for (final group in groups.entries) {
      final chapter =
          await Directory(p.join(output.path, (chapters.length + 1).toString()))
              .create();
      chapters.add(group.key == '.' ? '正文' : group.key.replaceAll('\\', '/'));
      for (var i = 0; i < group.value.length; i++) {
        final file = group.value[i];
        final target =
            p.join(chapter.path, '$i${p.extension(file.path).toLowerCase()}');
        final copied = await file.copy(target);
        bytes += await copied.length();
      }
    }
    final cover = await (covers.isEmpty ? pages.first : covers.first)
        .copy(p.join(output.path, 'cover.jpg'));
    bytes += await cover.length();
    return PreparedLocalComic(output.path, chapters, bytes / 1024 / 1024);
  }
}

/// Bounds actual decompressed bytes, rather than trusting the ZIP size header.
class _CheckedImageSink implements Sink<List<int>> {
  _CheckedImageSink(this.output, this.expectedSize, this.expectedCrc);
  final OutputFileStream output;
  final int expectedSize;
  final int expectedCrc;
  int size = 0;
  int crc = 0;
  @override
  void add(List<int> data) {
    size += data.length;
    if (size > expectedSize || size > LocalComicImporter.maxImageBytes) {
      throw const FormatException('压缩包图片大小与记录不符');
    }
    crc = getCrc32(data, crc);
    output.writeBytes(data);
  }

  @override
  void close() {
    if (size != expectedSize || crc != expectedCrc) {
      throw const FormatException('压缩包图片校验失败');
    }
  }
}
