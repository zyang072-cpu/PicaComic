import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart'
    show CookieManager, HeadlessInAppWebView, InAppWebViewSettings;
import 'package:pica_comic/components/components.dart';
import 'package:pica_comic/foundation/app.dart';
import 'package:pica_comic/foundation/log.dart';
import 'package:pica_comic/pages/webview.dart';
import 'package:html/parser.dart' as html;
import 'package:pica_comic/comic_source/comic_source.dart';
import 'package:pica_comic/network/base_comic.dart';
import 'package:pica_comic/network/http_client.dart';
import 'package:pica_comic/network/res.dart';

const _referer = 'https://www.pixiv.net/';
const pixivSourceKey = 'pixiv_artworks';

final ComicSource pixiv = ComicSource.named(
  name: 'Pixiv',
  key: pixivSourceKey,
  filePath: 'built-in',
  idMatcher: RegExp(r'^\d+$'),
  initData: (source) async {
    if (App.isMobile &&
        source.isLogin &&
        PixivWorks.sessionUser(await PixivWorks._webSession()) !=
            source.data['account']) {
      source.data.remove('account');
      await source.saveData();
    }
  },
  account: AccountConfig.named(
    onLogin: PixivWorks.login,
    logout: PixivWorks.logout,
    allowReLogin: false,
  ),
  explorePages: [
    ExplorePageData.named(
        title: 'Pixiv 主页',
        type: ExplorePageType.multiPageComicList,
        loadPage: PixivWorks.home),
    ExplorePageData.named(
        title: 'Pixiv 关注动态',
        type: ExplorePageType.multiPageComicList,
        loadPage: PixivWorks.following),
  ],
  favoriteData: FavoriteData(
      key: pixivSourceKey,
      title: 'Pixiv 收藏',
      multiFolder: true,
      loadFolders: ([id]) async => pixiv.isLogin
          ? const Res({'show': '公开收藏', 'hide': '非公开收藏'})
          : const Res.error('请先到「账号管理 → Pixiv」登录'),
      loadComic: PixivWorks.bookmarks),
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

  static const _loginHint = '请到「账号管理 → Pixiv」登录后重试';
  static const _site = 'www.pixiv.net';

  // Only the official webview holds the session. Source backups store the user ID.
  static Future<String?> _webSession() async {
    if (!App.isMobile) return null;
    try {
      final cookie = await CookieManager.instance()
          .getCookie(url: WebUri(_referer), name: 'PHPSESSID');
      return cookie?.value?.toString();
    } on PlatformException {
      Log.warning('Pixiv', '无法读取内置浏览器会话');
      return null;
    }
  }

  static String? sessionUser(String? value) =>
      RegExp(r'^([1-9][0-9]*)_[A-Za-z0-9%._-]+$')
          .firstMatch(value ?? '')
          ?.group(1);

  static Future<void> login(BuildContext context) async {
    if (!App.isMobile) {
      showToast(message: '当前版本的 Pixiv 账号登录支持安卓和 iOS');
      return;
    }
    final result = await App.to<bool>(
        context,
        () => Builder(
            builder: (page) => AppWebview(
                initialUrl:
                    'https://accounts.pixiv.net/login?return_to=https%3A%2F%2Fwww.pixiv.net%2F',
                onPageLoaded: (url, _) async {
                  final uri = Uri.tryParse(url);
                  if (uri?.scheme != 'https' || uri?.host != _site) return;
                  if (sessionUser(await _webSession()) != null &&
                      page.mounted &&
                      ModalRoute.of(page)?.isCurrent == true)
                    Navigator.pop(page, true);
                })));
    if (result == true) await _confirmSession();
  }

  static Future<void> _confirmSession() async {
    final cookie = await _webSession();
    final uid = sessionUser(cookie);
    if (uid == null) {
      if (pixiv.isLogin) {
        pixiv.data.remove('account');
        await pixiv.saveData();
        ComicSource.pageRevision.value++;
      }
      return;
    }
    final checked = await _load(
        '登录验证',
        _feedUri(1),
        (body) => body is Map && body['thumbnails'] is Map
            ? const Res(true)
            : const Res<bool>.error('登录验证失败'),
        session: cookie);
    if (checked.error) {
      showToast(message: checked.errorMessageWithoutNull);
      return;
    }
    pixiv.data['account'] = uid;
    await pixiv.saveData();
    ComicSource.pageRevision.value++;
  }

  static Future<void> logout() async {
    if (!App.isMobile) return;
    final manager = CookieManager.instance();
    for (final host in [_site, 'accounts.pixiv.net']) {
      final url = WebUri('https://$host/');
      await manager.deleteCookies(url: url, domain: '.pixiv.net');
      await manager.deleteCookies(url: url, domain: host);
    }
  }

  static Future<void> openHome(BuildContext context) async {
    if (!App.isMobile && !App.isMacOS) {
      if (await DesktopWebview.isAvailable())
        DesktopWebview(initialUrl: _referer).open();
      return;
    }
    await App.to(context,
        () => const AppWebview(initialUrl: _referer, browseResults: true));
    if (App.isMobile &&
        sessionUser(await _webSession()) != pixiv.data['account']) {
      await _confirmSession();
    }
  }

  static Future<Map<String, dynamic>> _browserRequest(Uri uri) async {
    if (uri.scheme != 'https' ||
        uri.host != _site ||
        !uri.path.startsWith('/ajax/')) {
      throw const FormatException('无效的 Pixiv 请求');
    }
    final done = Completer<Map<String, dynamic>>();
    final view = HeadlessInAppWebView(
      initialUrlRequest: URLRequest(url: WebUri(_referer)),
      initialSettings: InAppWebViewSettings(
          javaScriptEnabled: true, domStorageEnabled: true),
      onLoadStop: (controller, url) async {
        if (done.isCompleted || url?.host != _site) return;
        try {
          final request = jsonEncode(uri.toString());
          final result = await controller.callAsyncJavaScript(functionBody: '''
            const response = await fetch($request, {credentials: 'include', headers: {'Accept': 'application/json'}});
            return JSON.stringify({status: response.status, text: await response.text()});
          ''');
          final decoded = jsonDecode(result?.value?.toString() ?? '');
          if (!done.isCompleted)
            done.complete(Map<String, dynamic>.from(decoded));
        } catch (e) {
          if (!done.isCompleted) done.completeError(e);
        }
      },
    );
    try {
      await view.run();
      return await done.future.timeout(const Duration(seconds: 35));
    } finally {
      await view.dispose();
    }
  }

  static Future<Res<List<BaseComic>>> home(int page) {
    if (page > 1) return Future.value(Res([], subData: page));
    return _load('主页推荐', Uri.https(_site, '/ajax/top/illust', {'mode': 'all'}),
        homeResult,
        requiresLogin: true);
  }

  static Res<List<BaseComic>> homeResult(dynamic body) {
    final rows = body['thumbnails']['illust'] as List;
    final ids = body['page']['recommend']['ids'] as List;
    final byId = {
      for (final row in rows.whereType<Map>()) row['id'].toString(): row
    };
    return Res(
        _works(ids.map((id) => byId[id.toString()]).whereType<Map>().toList()),
        subData: 1);
  }

  static Future<Res<T>> _load<T>(
      String operation, Uri uri, Res<T> Function(dynamic) parse,
      {String? session, bool requiresLogin = false}) async {
    Log.info('Pixiv', '$operation 开始');
    try {
      final account = pixiv.data['account'];
      if (session == null && account != null) {
        final cookie = await _webSession();
        if (sessionUser(cookie) == account) session = cookie;
      }
      if (requiresLogin && session == null) {
        Log.info('Pixiv', '$operation 缺少有效登录会话');
        return const Res.error(_loginHint);
      }
      await setNetworkProxy();
      int status;
      String payload;
      if (session != null && App.isMobile) {
        final response = await _browserRequest(uri);
        status = response['status'] as int;
        payload = response['text'] as String;
      } else {
        final response = await _client.getUri<String>(uri,
            options: Options(
              followRedirects: false,
              headers: {if (session != null) 'Cookie': 'PHPSESSID=$session'},
            ));
        status = response.statusCode ?? 0;
        payload = response.data ?? '';
      }
      if (status != 200) {
        Log.warning('Pixiv', '$operation HTTP $status');
        return Res.error('Pixiv 返回 HTTP $status，请检查网页登录状态及网络');
      }
      final json = jsonDecode(payload);
      if (json is! Map || json['error'] == true) {
        Log.warning('Pixiv', '$operation 被站点拒绝 (HTTP $status)');
        return Res.error(requiresLogin
            ? _loginHint
            : (json is Map ? json['message']?.toString() : null) ??
                'Pixiv 返回异常');
      }
      final result = parse(json['body']);
      Log.info(
          'Pixiv', '$operation HTTP $status ${result.error ? '数据不完整' : '成功'}');
      return result;
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      Log.warning('Pixiv', '$operation ${e.type.name} HTTP ${status ?? "无响应"}');
      return Res.error(status == null
          ? '无法连接 Pixiv（${e.type.name}），请检查网络或应用代理'
          : 'Pixiv 返回 HTTP $status${status == 401 ? '，$_loginHint' : ''}');
    } on FormatException {
      Log.warning('Pixiv', '$operation 响应不是有效的 JSON');
      return const Res.error('Pixiv 返回了网页或无效数据，请检查网络及网页登录状态');
    } catch (e) {
      Log.warning('Pixiv', '$operation ${e.runtimeType}');
      return const Res.error('无法解析 Pixiv 返回的数据');
    }
  }

  static Uri _feedUri(int page) => Uri.https(
      _site, '/ajax/follow_latest/illust', {'p': '$page', 'mode': 'all'});

  static Future<Res<List<BaseComic>>> following(int page) =>
      _load('关注动态', _feedUri(page), (body) => followResult(body, page),
          requiresLogin: true);

  static Res<List<BaseComic>> followResult(dynamic body, int page) {
    final rows = body['thumbnails']['illust'] as List;
    final ids = body['page']?['ids'] as List?;
    final byId = {
      for (final row in rows.whereType<Map>()) row['id'].toString(): row
    };
    final ordered = ids == null
        ? rows
        : ids.map((id) => byId[id.toString()]).whereType<Map>().toList();
    return Res(_works(ordered),
        subData: ordered.isEmpty || body['page']?['isLastPage'] == true
            ? page
            : null);
  }

  static Future<Res<List<BaseComic>>> bookmarks(int page,
      [String? folder]) async {
    final uid = pixiv.data['account'];
    if (uid is! String || !_validId(uid)) return const Res.error(_loginHint);
    final uri = Uri.https(_site, '/ajax/user/$uid/illusts/bookmarks', {
      'tag': '',
      'offset': '${(page - 1) * 48}',
      'limit': '48',
      'rest': folder == 'hide' ? 'hide' : 'show'
    });
    return _load('收藏', uri, (body) => bookmarkResult(body, page),
        requiresLogin: true);
  }

  static Res<List<BaseComic>> bookmarkResult(dynamic body, int page) {
    final rows = body['works'] as List;
    final total = body['total'];
    return Res(_works(rows),
        subData: rows.isEmpty
            ? page
            : total is int
                ? (total / 48).ceil()
                : null);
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
    return _load('搜索', uri, (body) => searchResult(body, manga, page));
  }

  static Res<List<BaseComic>> searchResult(dynamic body, bool manga, int page) {
    final section = body[manga ? 'manga' : 'illustManga'];
    final rows = section['data'] as List;
    final last = section['lastPage'];
    final total = section['total'];
    final maxPage =
        last is int ? last : (total is int ? (total / 60).ceil() : null);
    return Res(_works(rows), subData: rows.isEmpty ? page : maxPage);
  }

  static List<BaseComic> _works(List rows) {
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
          (row['tags'] as List? ?? []).whereType<String>().toList(),
          '${row['pageCount'] ?? 1} P',
          pixivSourceKey));
    }
    return works;
  }

  static bool _validId(String id) => RegExp(r'^[0-9]+$').hasMatch(id);

  static Future<Res<ComicInfoData>> details(String id) async {
    if (!_validId(id)) return const Res.error('Pixiv 作品 ID 无效');
    return _load('详情', Uri.https('www.pixiv.net', '/ajax/illust/$id'),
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
        '分页', Uri.https('www.pixiv.net', '/ajax/illust/$id/pages'), pageResult);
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
