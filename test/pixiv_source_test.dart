import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pica_comic/base.dart';
import 'package:pica_comic/comic_source/built_in/pixiv.dart';
import 'package:pica_comic/comic_source/comic_source.dart';
import 'package:pica_comic/pages/comic_page.dart';
import 'package:pica_comic/pages/nhentai/comic_page.dart';
import 'package:pica_comic/pages/reader/comic_reading_page.dart';
import 'package:pica_comic/tools/app_links.dart';

void main() {
  test(
      'recognized work links open details; other destinations remain web pages',
      () {
    for (final url in [
      'https://www.pixiv.net/artworks/42',
      'https://www.pixiv.net/en/artworks/42?utm_source=test',
      'https://www.pixiv.net/member_illust.php?mode=medium&illust_id=42',
      'https://pixiv.net/i/42',
    ]) {
      final page = comicPageForLink(Uri.parse(url)) as ComicPage;
      expect((page.sourceKey, page.id), (pixivSourceKey, '42'));
    }
    expect(comicPageForLink(Uri.parse('https://nhentai.net/g/123/')),
        isA<NhentaiComicPage>());
    for (final url in [
      'https://www.pixiv.net/users/42',
      'https://nhentai.net/login/',
      'https://hitomi.la/',
      'https://nhentai.net/g/wrong',
      'https://www.pixiv.net.invalid/artworks/42'
    ]) {
      expect(canHandle(url), isFalse);
    }
  });

  testWidgets('opening a work keeps the underlying result route for Back',
      (tester) async {
    final sources = ComicSource.sources;
    addTearDown(() => ComicSource.sources = sources);
    ComicSource.sources = [
      ComicSource.named(
          name: 'Pixiv',
          key: pixivSourceKey,
          filePath: 'built-in',
          comicPageBuilder: (_, id, cover) => Scaffold(body: Text('Work $id')))
    ];
    await tester.pumpWidget(MaterialApp(
        home: Builder(
            builder: (context) => Scaffold(
                body: TextButton(
                    onPressed: () => handleAppLinks(
                        Uri.parse('https://www.pixiv.net/artworks/42'),
                        from: context),
                    child: const Text('Search results'))))));
    await tester.tap(find.text('Search results'));
    await tester.pumpAndSettle();
    expect(find.text('Work 42'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Search results'), findsOneWidget);
  });

  test('old six-source settings enable Pixiv independently', () {
    final old = appdata.settings[82];
    addTearDown(() => appdata.settings[82] = old);
    appdata.settings[82] = '101001';
    expect(appdata.appSettings.isComicSourceEnabled(pixivSourceKey), isTrue);
    appdata.appSettings.setComicSourceEnabled(pixivSourceKey, false);
    expect(appdata.settings[82], '1010010');
  });

  test(
      'search reads server pagination and excludes masked entries and animations',
      () {
    final row = {
      'id': '42',
      'title': 'Sketch',
      'url': 'cover',
      'tags': ['drawing'],
      'illustType': 0
    };
    for (final manga in [true, false]) {
      final result = PixivWorks.searchResult({
        (manga ? 'manga' : 'illustManga'): {
          'data': [
            row,
            {...row, 'illustType': 2},
            {...row, 'isMasked': true}
          ],
          'lastPage': 7,
        }
      }, manga, 1);
      expect(result.data.single.id, '42');
      expect(result.subData, 7);
    }
  });

  test(
      'details survive storage and the reader supports chapterless multipage works',
      () {
    final result = PixivWorks.detailResult('42', {
      'illustId': '42',
      'illustTitle': 'Sketch',
      'description': '<b>Leaf</b>',
      'urls': {'regular': 'cover'},
      'tags': {
        'tags': [
          {'tag': 'tree'}
        ]
      }
    });
    final info = ComicInfoData.fromJson(result.data.toJson());
    expect(info.description, 'Leaf');
    expect(info.chapters, isNull);
    expect(info.tags['标签'], ['tree']);
    final reader = CustomReadingData('42', info.title, pixiv, info.chapters);
    expect(reader.buildImageKey(1, 1, 'page'), contains('page'));
    expect(
        PixivWorks.pageResult([
          {
            'urls': {'original': 'p0'}
          },
          {
            'urls': {'regular': 'p1'}
          }
        ]).data,
        ['p0', 'p1']);
    expect(
        PixivWorks.pageResult([
          {'urls': {}}
        ]).error,
        isTrue);
    expect(PixivWorks.detailResult('42', {'illustType': 2}).error, isTrue);
  });
}
