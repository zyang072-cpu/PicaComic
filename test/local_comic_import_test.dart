import 'dart:io';
import 'dart:convert';
import 'package:archive/archive_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pica_comic/tools/local_comic_import.dart';

void main() {
  late Directory root, library;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('pica-local-test-');
    library = await Directory(p.join(root.path, 'library')).create();
  });
  tearDown(() async => root.delete(recursive: true));

  Future<File> zip(Map<String, String> files,
      {String name = 'comic.cbz'}) async {
    final archive = Archive();
    files.forEach((name, content) {
      final bytes = utf8.encode(content);
      archive.addFile(ArchiveFile(name, bytes.length, bytes));
    });
    return File(p.join(root.path, name))
        .writeAsBytes(ZipEncoder().encode(archive)!);
  }

  test('CBZ wrapper, nested chapters and pages use natural numeric order',
      () async {
    final source = await zip({
      'Book/Chapter 10/1.jpg': 'C10',
      'Book/Chapter 2/10.jpg': 'P10',
      'Book/Chapter 2/2.jpg': 'P2',
      'Book/cover.png': 'COVER',
      '__MACOSX/._cover.png': 'IGNORE',
      'Book/ComicInfo.xml': '<ComicInfo/>',
    });
    final result =
        await LocalComicImporter.fromArchive(source.path, library.path);
    expect(result.chapters, ['Book/Chapter 2', 'Book/Chapter 10']);
    expect(
        await File(p.join(result.directory, '1/0.jpg')).readAsString(), 'P2');
    expect(
        await File(p.join(result.directory, '1/1.jpg')).readAsString(), 'P10');
    expect(await File(p.join(result.directory, 'cover.jpg')).readAsString(),
        'COVER');
    expect(await source.exists(), isTrue);
    expect(
        await Directory(p.join(p.dirname(result.directory), 'source')).exists(),
        isFalse);
  });
  test(
      'directory import preserves original files and supports a single chapter',
      () async {
    final source = await Directory(p.join(root.path, 'source')).create();
    await File(p.join(source.path, '10.webp')).writeAsString('TEN');
    await File(p.join(source.path, '2.webp')).writeAsString('TWO');
    final result =
        await LocalComicImporter.fromDirectory(source.path, library.path);
    expect(result.chapters, ['正文']);
    expect(
        await File(p.join(result.directory, '1/0.webp')).readAsString(), 'TWO');
    expect(await File(p.join(source.path, '2.webp')).readAsString(), 'TWO');
  });
  test('same title imports allocate separate directories', () async {
    final source = await zip({'1.jpg': 'ONE'});
    final a = await LocalComicImporter.fromArchive(source.path, library.path);
    final b = await LocalComicImporter.fromArchive(source.path, library.path);
    expect(a.directory, isNot(b.directory));
  });
  test('traversal is rejected before any archive entry can be copied',
      () async {
    final source = await zip({'normal/1.jpg': 'ONE', '../escape.jpg': 'BAD'});
    await expectLater(LocalComicImporter.fromArchive(source.path, library.path),
        throwsFormatException);
    expect(await library.list().length, 0);
    expect(await File(p.join(root.path, 'escape.jpg')).exists(), isFalse);
  });
  test('empty and damaged archives leave no partial import', () async {
    final empty = await zip({'README.txt': 'text'});
    await expectLater(LocalComicImporter.fromArchive(empty.path, library.path),
        throwsFormatException);
    final broken =
        await File(p.join(root.path, 'broken.zip')).writeAsString('not a zip');
    await expectLater(LocalComicImporter.fromArchive(broken.path, library.path),
        throwsA(anything));
    expect(await library.list().length, 0);
  });
  test('CRC errors reject data and remove the staging directory', () async {
    final source = await zip({'1.jpg': 'ORIGINAL_UNIQUE_CONTENT'});
    final bytes = await source.readAsBytes();
    // Change the expected central-directory CRC while leaving compressed data intact.
    for (var i = 0; i < bytes.length - 20; i++) {
      if (bytes[i] == 0x50 &&
          bytes[i + 1] == 0x4b &&
          bytes[i + 2] == 1 &&
          bytes[i + 3] == 2) {
        bytes[i + 16] ^= 0xff;
        break;
      }
    }
    await source.writeAsBytes(bytes);
    await expectLater(LocalComicImporter.fromArchive(source.path, library.path),
        throwsFormatException);
    expect(await library.list().length, 0);
  });
  test('Windows and POSIX absolute and parent paths are rejected', () {
    for (final name in [
      '/root/1.jpg',
      '../1.jpg',
      r'a\..\1.jpg',
      r'C:\1.jpg'
    ]) {
      expect(() => LocalComicImporter.safeArchivePath(name),
          throwsFormatException);
    }
    expect(LocalComicImporter.isImage('README'), isFalse);
  });
  test('import cannot recursively copy the download library into itself',
      () async {
    await expectLater(LocalComicImporter.fromDirectory(root.path, library.path),
        throwsFormatException);
    expect(await library.list().length, 0);
  });
}
