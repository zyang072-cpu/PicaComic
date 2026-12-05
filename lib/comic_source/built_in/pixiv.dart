import 'dart:collection';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:html/parser.dart' as html;
import 'package:pica_comic/comic_source/comic_source.dart';
import 'package:pica_comic/network/base_comic.dart';
import 'package:pica_comic/network/http_client.dart';
import 'package:pica_comic/network/res.dart';

const _referer = 'https://www.pixiv.net/';
const pixivSourceKey = 'pixiv_artworks';

final pixiv = ComicSource.named(
  name: 'Pixiv',
  key: pixivSourceKey,
  filePath: 'built-in',
  idMatcher: RegExp(r'^\d+$'),
  searchPageData: SearchPageData.named(
    searchOptions: [
      SearchOptions(
          LinkedHashMap.of({'artworks': '插画和漫画', 'manga': '漫画'}), '作品类型')
    ],
    loadPage: (keyword, page, options) =>
        PixivWorks.search(keyword, page, options.firstOrNull == 'manga'),
  ),
  loadComicInfo: PixivWorks.details,
  loadComicPages: (id, _) => PixivWorks.pages(id),
  getImageLoadingConfig: (_, id, __) => {
    'headers': {'Referer': '${_referer}artworks/$id'}
  },
  getThumbnailLoadingConfig: (_) => {
    'headers': {'Referer': _referer}
  },
);

class PixivWorks {
  static final _client = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 15),
    receiveTimeout: const Duration(seconds: 20),
    headers: {'Referer': _referer, 'Accept': 'application/json'},
    responseType: ResponseType.plain,
  ));

  static Future<Res<T>> _load<T>(
      Uri uri, Res<T> Function(dynamic) parse) async {
    try {
      await setNetworkProxy();
      final response = await _client.getUri<String>(uri);
      final json = jsonDecode(response.data ?? '');
      if (json['error'] == true) {
        return Res.error(json['message']?.toString() ?? 'Pixiv 无法访问该作品');
      }
      return parse(json['body']);
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      return Res.error(status == null
          ? '无法连接 Pixiv（${e.type.name}）'
          : 'Pixiv 返回 HTTP $status');
    } on FormatException catch (e) {
      return Res.error(e.message);
    } catch (_) {
      return const Res.error('无法解析 Pixiv 返回的数据');
    }
  }

  static Future<Res<List<BaseComic>>> search(
      String keyword, int page, bool manga) {
    final type = manga ? 'manga' : 'artworks';
    final uri = Uri(scheme: 'https', host: 'www.pixiv.net', pathSegments: [
      'ajax',
      'search',
      type,
      keyword
    ], queryParameters: {
      'word': keyword,
      'p': '$page',
      'order': 'date_d',
      's_mode': 's_tag',
      'type': manga ? 'manga' : 'all'
    });
    return _load(uri, (body) => searchResult(body, manga, page));
  }

  static Res<List<BaseComic>> searchResult(dynamic body, bool manga, int page) {
    final section = body[manga ? 'manga' : 'illustManga'];
    final rows = section['data'] as List;
    final works = <CustomComic>[];
    for (final row in rows.whereType<Map>()) {
      if (row['isMasked'] == true ||
          row['illustType'].toString() == '2' ||
          row['id'] == null ||
          row['title'] is! String ||
          row['url'] is! String) continue;
      works.add(CustomComic(
          row['title'],
          row['userName'] ?? '',
          row['url'],
          row['id'].toString(),
          List<String>.from(row['tags'] ?? []),
          '${row['pageCount'] ?? 1} P',
          pixivSourceKey));
    }
    final last = section['lastPage'];
    final total = section['total'];
    final maxPage =
        last is int ? last : (total is int ? (total / 60).ceil() : null);
    return Res(works, subData: rows.isEmpty ? page : maxPage);
  }

  static bool _validId(String id) => RegExp(r'^[0-9]+$').hasMatch(id);

  static Future<Res<ComicInfoData>> details(String id) async {
    if (!_validId(id)) return const Res.error('Pixiv 作品 ID 无效');
    return _load(Uri.https('www.pixiv.net', '/ajax/illust/$id'),
        (body) => detailResult(id, body));
  }

  static Res<ComicInfoData> detailResult(String id, dynamic body) {
    if (body['illustType'].toString() == '2')
      return const Res.error('此作品为 Pixiv 动图，阅读器当前支持静态插画和漫画');
    final urls = body['urls'];
    final cover = urls?['regular'] ?? urls?['small'] ?? urls?['original'];
    if (body['illustId'].toString() != id ||
        body['illustTitle'] is! String ||
        cover is! String) {
      return const Res.error('该 Pixiv 作品暂时无法读取');
    }
    final tags = (body['tags']?['tags'] as List? ?? [])
        .whereType<Map>()
        .map((tag) => tag['tag'])
        .whereType<String>()
        .toList();
    return Res(ComicInfoData(
        body['illustTitle'],
        body['userName'],
        cover,
        html.parseFragment(body['description'] ?? '').text,
        {'标签': tags},
        null,
        null,
        null,
        0,
        null,
        pixivSourceKey,
        id));
  }

  static Future<Res<List<String>>> pages(String id) async {
    if (!_validId(id)) return const Res.error('Pixiv 作品 ID 无效');
    return _load(
        Uri.https('www.pixiv.net', '/ajax/illust/$id/pages'), pageResult);
  }

  static Res<List<String>> pageResult(dynamic body) {
    final pages = <String>[];
    for (final page in body as List) {
      final urls = page['urls'];
      final url = urls?['original'] ?? urls?['regular'];
      if (url is! String || url.isEmpty)
        return const Res.error('Pixiv 返回的作品分页不完整');
      pages.add(url);
    }
    return pages.isEmpty ? const Res.error('该作品没有可读页面') : Res(pages);
  }
}
