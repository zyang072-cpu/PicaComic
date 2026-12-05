import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart';
import 'package:pica_comic/network/nhentai_network/parser.dart';

void main() {
  final parser = NhentaiParser('https://nhentai.net');
  const gallery = '''
    <h1 class="title">Example title</h1>
    <div id="cover"><a><img src="//t.nhentai.net/galleries/123/cover.webp"></a></div>
    <div class="tag-container">Tags: <span class="name">sample</span></div>
    <a class="gallerythumb"><img src="/galleries/123/1t.webp"></a>
    <div class="gallery">Advertisement</div>
  ''';
  test('plain titles and src images do not require old data-src attributes',
      () {
    final comic = parser.details(gallery, '42');
    expect(comic.title, 'Example title');
    expect(comic.cover, 'https://t.nhentai.net/galleries/123/cover.webp');
    expect(comic.thumbnails, ['https://t.nhentai.net/galleries/123/1t.webp']);
    expect(comic.tags['Tags'], ['sample']);
    expect(comic.recommendations, isEmpty);
    expect(comic.favorite, isFalse);
  });
  test('old lazy images and span titles remain supported', () {
    final comic = parser.details(
        gallery
            .replaceAll('src=', 'data-src=')
            .replaceAll('Example title', '<span>Example</span> title'),
        '42');
    expect(comic.title, 'Example title');
  });
  test('verification and missing gallery pages report a useful format error',
      () {
    expect(() => parser.details('<title>Just a moment</title>', '42'),
        throwsFormatException);
  });
  test('gallery cards accept native lazy loading and current language classes',
      () {
    final card = parseFragment('''
      <div class="gallery lang-cn"><a href="/g/42/"><img src="//t.nhentai.net/a.webp"></a>
      <div class="caption">Example</div></div>''').querySelector('.gallery')!;
    expect(parser.brief(card).lang, '中文');
    expect(parser.brief(card).id, '42');
  });
  final v2 = <String, dynamic>{
    'id': 42,
    'title': {'pretty': 'Example'},
    'cover': {'path': 'galleries/123/cover.webp'},
    'pages': [
      {'path': 'galleries/123/1.avif', 'thumbnail': 'galleries/123/1t.webp'},
      {'path': '//i.nhentai.net/galleries/123/2.webp'}
    ],
    'tags': [
      {'type': 'artist', 'name': 'Example artist'}
    ],
  };
  test(
      'API v2 metadata and image paths are decoded without guessing extensions',
      () {
    expect(parser.apiDetails(v2, '42').title, 'Example');
    expect(parser.apiImages(v2), [
      'https://i.nhentai.net/galleries/123/1.avif',
      'https://i.nhentai.net/galleries/123/2.webp'
    ]);
  });
  final legacy = <String, dynamic>{
    'id': 42,
    'media_id': '123',
    'images': {
      'pages': [
        {'t': 'j'},
        {'t': 'w'},
        {'t': 'a'}
      ]
    }
  };
  test('legacy escaped JSON.parse embedded galleries remain readable', () {
    final serialized = jsonEncode(jsonEncode(legacy));
    final images = parser.embeddedImages(
        '<script>window._gallery = JSON.parse($serialized); next();</script>');
    expect(images.last, 'https://i.nhentai.net/galleries/123/3.avif');
  });
  test('direct embedded objects can contain escaped quotes and braces', () {
    final data = {...legacy, 'title': 'example } " title'};
    expect(
        parser.embeddedImages(
            '<script>window._gallery = ${jsonEncode(data)};next()</script>'),
        parser.apiImages(legacy));
  });
  test('unsupported image types and incomplete API responses fail explicitly',
      () {
    expect(
        () => parser.apiImages({
              'id': 42,
              'pages': [{}]
            }),
        throwsFormatException);
    expect(
        () => parser.galleryJson('{"error":"missing"}'), throwsFormatException);
  });
}
