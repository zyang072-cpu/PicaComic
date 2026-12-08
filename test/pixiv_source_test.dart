import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pica_comic/base.dart';
import 'package:pica_comic/comic_source/built_in/pixiv.dart';
import 'package:pica_comic/comic_source/comic_source.dart';
import 'package:pica_comic/pages/comic_page.dart';
import 'package:pica_comic/pages/explore_page.dart';
import 'package:pica_comic/pages/category_page.dart';
import 'package:pica_comic/pages/nhentai/comic_page.dart';
import 'package:pica_comic/pages/reader/comic_reading_page.dart';
import 'package:pica_comic/tools/app_links.dart';

void main() {
  test('Pixiv homepage displays recommendation IDs in server order', () {
    Map<String, Object> row(String id) => {'id': id, 'title': id, 'url': 'cover', 'illustType': 0};
    final result = PixivWorks.homeResult({
      'page': {'recommend': {'ids': ['2', '1']}},
      'thumbnails': {'illust': [row('1'), row('2'), row('3')]}
    });
    expect(result.data.map((e) => e.id), ['2', '1']);
    expect(result.subData, 1);
  });

  testWidgets(
      'disabled sources stay hidden in exploration and categories with old settings',
      (tester) async {
    final old = List<String>.of(appdata.settings);
    final sources = ComicSource.sources;
    addTearDown(() {
      appdata.settings.setAll(0, old);
      ComicSource.sources = sources;
    });
    ComicSource.sources = [...ComicSource.builtIn];
    appdata.settings[82] = '0000000';
    appdata.settings[77] = 'nhentai,Pixiv 关注动态';
    appdata.settings[67] = 'nhentai';
    await tester
        .pumpWidget(const MaterialApp(home: Scaffold(body: ExplorePage())));
    expect(find.text('没有已启用的探索页面'), findsOneWidget);
    expect(find.byType(FloatingActionButton), findsNothing);
    await tester
        .pumpWidget(const MaterialApp(home: Scaffold(body: AllCategoryPage())));
    expect(find.text('没有已启用的分类页面'), findsOneWidget);
    expect(find.text('nhentai'), findsNothing);
  });

  test(
      'display lists honor source flags even if the old registry is still loaded',
      () {
    final old = appdata.settings[82];
    final originalSources = ComicSource.sources;
    addTearDown(() {
      appdata.settings[82] = old;
      ComicSource.sources = originalSources;
    });
    ComicSource.sources = [...ComicSource.builtIn];
    appdata.settings[82] = '0000001';
    expect(ComicSource.enabledSources.map((e) => e.key), [pixivSourceKey]);
    expect(getFavoriteDataOrNull('jm'), isNull);
    expect(getFavoriteDataOrNull(pixivSourceKey), isNotNull);
    appdata.appSettings.setComicSourceEnabled(pixivSourceKey, false);
    expect(ComicSource.enabledSources, isEmpty);
    expect(getFavoriteDataOrNull(pixivSourceKey), isNull);
  });

  test(
      'Pixiv personal feeds preserve server order and honor bookmark pagination',
      () {
    Map<String, Object> work(String id) =>
        {'id': id, 'title': id, 'url': 'cover', 'illustType': 0};
    final result = PixivWorks.followResult({
      'page': {
        'ids': ['2', '1'],
        'isLastPage': true
      },
      'thumbnails': {
        'illust': [work('1'), work('2'), work('3')]
      }
    }, 3);
    expect(result.data.map((e) => e.id), ['2', '1']);
    expect(result.subData, 3);
    expect(
        PixivWorks.bookmarkResult({
          'works': [work('1')],
          'total': 49
        }, 1)
            .subData,
        2);
    expect(PixivWorks.sessionUser('123_example'), '123');
    expect(PixivWorks.sessionUser('123_example; incr'), isNull);
    expect(
        (pixiv.explorePages.map((e) => e.title)), ['Pixiv 主页', 'Pixiv 关注动态']);
  });

  test('personal Pixiv feeds give a login prompt for guests', () async {
    expect((await PixivWorks.following(1)).errorMessage, contains('登录'));
    expect(
        (await PixivWorks.bookmarks(1, 'hide')).errorMessage, contains('登录'));
  });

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
