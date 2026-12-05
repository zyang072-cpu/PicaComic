import 'dart:ffi';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/open.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:pica_comic/base.dart';
import 'package:pica_comic/foundation/app.dart';
import 'package:pica_comic/foundation/history.dart';
import 'package:pica_comic/network/download.dart';
import 'package:pica_comic/network/local_comic.dart';
import 'package:pica_comic/pages/reader/comic_reading_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
      'import survives database reopen, reads offline, preserves progress and deletes safely',
      () async {
    final libraryPath = Platform.environment['SQLITE3_LIBRARY_PATH'];
    if (libraryPath != null) {
      open.overrideFor(
          OperatingSystem.windows, () => DynamicLibrary.open(libraryPath));
    }
    final root = await Directory.systemTemp.createTemp('pica-storage-test-');
    App.dataPath = root.path;
    final library = await Directory(p.join(root.path, 'downloads')).create();
    final source = await Directory(p.join(root.path, 'source')).create();
    await File(p.join(source.path, '1.png')).writeAsBytes([1, 2, 3]);
    await File(p.join(source.path, '2.png')).writeAsBytes([4, 5, 6]);
    appdata.settings[22] = library.path;
    final manager = DownloadManager();
    try {
      await manager.init();
      final imported =
          await manager.importLocalComic(source.path, '本地测试漫画', archive: false);
      manager.dispose();
      await manager.init();
      final reopened =
          await manager.getComicOrNull(imported.id) as LocalDownloadedComic;
      expect(reopened.name, '本地测试漫画');
      expect(reopened.eps, ['正文']);
      expect(await manager.getCover(reopened.id).readAsBytes(), [1, 2, 3]);
      final reader = LocalReadingData(reopened);
      expect((await reader.loadEp(1)).data.length, 2);
      final loaded = await reader.loadImage(1, 1, '').last;
      expect(await File(loaded.getFile().path).readAsBytes(), [4, 5, 6]);
      await HistoryManager().init();
      final history = await History.findOrCreate(reopened);
      history.ep = 1;
      history.page = 2;
      await HistoryManager().saveReadHistory(history, false);
      final database = sqlite3.open(p.join(root.path, 'history.db'));
      try {
        final row = database.select(
            'SELECT * FROM history WHERE target = ?', [reopened.id]).single;
        expect(row['type'], HistoryType.local.value);
        expect(row['ep'], 1);
        expect(row['page'], 2);
      } finally {
        database.dispose();
      }
      await manager.delete([reopened.id]);
      expect(await manager.getComicOrNull(reopened.id), isNull);
      expect(
          await Directory(p.join(library.path, reopened.id)).exists(), isFalse);
      expect(await File(p.join(source.path, '1.png')).exists(), isTrue);
    } finally {
      manager.dispose();
      // HistoryManager owns a process-long connection; Windows cannot unlink its
      // database until the test isolate exits. Other test data can be removed.
      await library.delete(recursive: true);
      await source.delete(recursive: true);
    }
  },
      skip: Platform.isWindows &&
              Platform.environment['SQLITE3_LIBRARY_PATH'] == null
          ? 'Set SQLITE3_LIBRARY_PATH to a Flutter-compatible sqlite3.dll'
          : false);
}
