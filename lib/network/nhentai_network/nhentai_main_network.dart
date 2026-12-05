import 'dart:convert';
import 'dart:io';
import '../../foundation/def.dart' show appVersion;
import '../http_client.dart';
import 'session.dart';
import '../../comic_source/built_in/nhentai.dart' show nhentai;
import 'package:dio/dio.dart';
import 'package:html/dom.dart';
import 'package:pica_comic/base.dart';
import 'package:pica_comic/foundation/app.dart';
import 'package:pica_comic/foundation/log.dart';
import 'package:pica_comic/network/cloudflare.dart';
import 'package:pica_comic/network/cookie_jar.dart';
import 'package:pica_comic/network/res.dart';
import 'package:pica_comic/tools/extensions.dart';
import 'package:pica_comic/pages/pre_search_page.dart';
import '../app_dio.dart';
import 'models.dart';
import 'parser.dart';
import 'package:html/parser.dart';

export 'models.dart';

class NhentaiNetwork {
  factory NhentaiNetwork() => _cache ?? (_cache = NhentaiNetwork._create());

  NhentaiNetwork._create();

  static NhentaiNetwork? _cache;

  SingleInstanceCookieJar? cookieJar;

  bool logged = false;

  String get baseUrl => appdata.settings[48];

  late Dio dio;

  Future<void> init() async {
    cookieJar = SingleInstanceCookieJar.instance;
    logged =
        _officialSite && (hasNhSession(_storedSession) || _apiKey.isNotEmpty);
    if (_officialSite && logged != nhentai.isLogin) {
      nhentai.data['account'] = logged ? 'ok' : null;
      await nhentai.saveData();
    }
    dio = logDio(BaseOptions(
      headers: {
        "Accept":
            "text/html,application/xhtml+xml,application/xml;q=0.9,image/avif,image/webp,image/apng,*/*;q=0.8,application/signed-exchange;v=b3;q=0.7",
        "Accept-Language": "zh-CN,zh-TW;q=0.9,zh;q=0.8,en-US;q=0.7,en;q=0.6",
        "Referer": "$baseUrl/",
      },
      validateStatus: (i) => i == 200 || i == 302,
    ));
    dio.interceptors.add(CookieManagerSql(cookieJar!));
    dio.interceptors.add(CloudflareInterceptor());
  }

  void logout() {
    logged = false;
    _galleryCache.clear();
    for (final name in nhCookieNames) {
      cookieJar?.deleteNamedForHost(Uri.https('nhentai.net', '/'), name);
    }
    _apiKey = '';
  }

  Map<String, String> get _storedSession => {
        for (final c
            in cookieJar?.loadForRequest(Uri.https('nhentai.net', '/')) ??
                <Cookie>[])
          if (nhCookieNames.contains(c.name)) c.name: c.value,
      };

  // Store the API key separately from cookies so HTML and image requests never receive it.
  String get _apiKey => nhentai.data['apiKey'] as String? ?? '';
  set _apiKey(String value) {
    if (value.isEmpty) {
      nhentai.data.remove('apiKey');
    } else {
      nhentai.data['apiKey'] = value;
    }
  }

  Future<Res<bool>> saveSession(Map<String, String> cookies,
      {String key = ''}) async {
    if (cookieJar == null) await init();
    final check = await _api('favorites',
        query: {'page': '1'}, session: cookies, apiKey: key);
    if (check.error) return Res.fromErrorRes(check);
    if (check.dataOrNull is! Map || check.data['result'] is! List) {
      return const Res.error('站点未确认登录');
    }
    logout();
    _apiKey = key;
    cookieJar!.saveFromResponse(Uri.https('nhentai.net', '/'), [
      for (final entry in cookies.entries)
        if (nhCookieNames.contains(entry.key))
          Cookie(entry.key, entry.value)..secure = true,
    ]);
    logged = true;
    return const Res(true);
  }

  Future<Res<dynamic>> _api(String path,
      {String method = 'GET',
      bool account = false,
      Map<String, String>? query,
      Map<String, String>? session,
      String? apiKey}) async {
    final cookies =
        session ?? (account ? _storedSession : const <String, String>{});
    final token = nhAccessToken(cookies);
    final key = apiKey ?? (account ? _apiKey : '');
    final uri = Uri.https('nhentai.net', '/api/v2/$path', query);
    final client = Dio(BaseOptions(
      followRedirects: false,
      connectTimeout: const Duration(seconds: 12),
      receiveTimeout: const Duration(seconds: 15),
      responseType: ResponseType.plain,
      headers: {
        'Accept': 'application/json',
        'User-Agent': 'PicaComic-Maintenance/$appVersion',
        if (key.isNotEmpty)
          'Authorization': 'Key $key'
        else if (token != null)
          'Authorization': 'User $token'
        else if (cookies.containsKey('sessionid'))
          'Cookie': 'sessionid=${cookies['sessionid']}',
      },
    ));
    try {
      await setNetworkProxy();
      final response = await client.requestUri<String>(uri,
          options: Options(method: method));
      final data = response.data;
      return Res<dynamic>(
          data == null || data.isEmpty ? true : jsonDecode(data));
    } on DioException catch (e) {
      if (e.response?.headers.value('cf-mitigated') == 'challenge') {
        return const Res.error('CloudflareException: https://nhentai.net/');
      }
      final status = e.response?.statusCode;
      if (status == 401)
        return const Res(null,
            errorMessage: 'NH 未接受登录凭据（HTTP 401）', subData: 401);
      return Res.error(
          'NH API：${status == null ? e.type.name : 'HTTP $status'}');
    } on FormatException {
      return const Res.error('NH API 返回了无法识别的数据');
    } finally {
      client.close();
    }
  }

  Future<Res<List<NhentaiComicBrief>>> _list(
      String path, Map<String, String> query,
      {bool account = false}) async {
    final response = await _api(path, query: query, account: account);
    if (response.error) return Res.fromErrorRes(response);
    try {
      final data = response.data;
      return Res(parser.apiBriefs(data is List ? data : data['result']),
          subData: data is Map ? data['num_pages'] : null);
    } catch (_) {
      return const Res.error('NH 列表格式有变，无法解析');
    }
  }

  Future<Res<String>> get(String url) async {
    if (cookieJar == null) {
      await init();
    }
    try {
      var res = await dio.get<String>(url);
      if (res.statusCode == 302) {
        return Res(res.headers["Location"]?.first ??
            res.headers["location"]?.first ??
            "");
      }
      return Res(res.data);
    } catch (e) {
      return Res(null, errorMessage: e.toString());
    }
  }

  Future<Res<String>> post(String url, dynamic data,
      [Map<String, String>? headers]) async {
    if (cookieJar == null) {
      await init();
    }
    try {
      var res = await dio.post<String>(url,
          data: data, options: Options(headers: headers));
      return Res(res.data);
    } catch (e) {
      return Res(null, errorMessage: e.toString());
    }
  }

  NhentaiParser get parser => NhentaiParser(baseUrl);

  NhentaiComicBrief parseComic(Element comicDom) => parser.brief(comicDom);

  final _galleryCache = <String, Map<String, dynamic>>{};

  bool get _officialSite => Uri.parse(baseUrl).host == 'nhentai.net';

  Future<Res<Map<String, dynamic>>> _getGallery(String id) async {
    if (_galleryCache.containsKey(id)) return Res(_galleryCache[id]);
    var response = await _api('galleries/$id',
        account: logged,
        query: {'include': logged ? 'related,favorite' : 'related'});
    if (logged && response.subData == 401) {
      response = await _api('galleries/$id', query: {'include': 'related'});
    }
    if (response.error) return Res.fromErrorRes(response);
    try {
      final data = response.data as Map<String, dynamic>;
      if (data['id'].toString() != id)
        throw const FormatException('Gallery ID mismatch');
      if (_galleryCache.length >= 12)
        _galleryCache.remove(_galleryCache.keys.first);
      _galleryCache[id] = data;
      return Res(data);
    } catch (e) {
      return Res.error('Invalid gallery API data: $e');
    }
  }

  List<T> removeNullValue<T extends Object>(List<T?> list) {
    while (list.remove(null)) {}
    return List.from(list);
  }

  Future<Res<NhentaiHomePageData>> getHomePage([int? page]) async {
    if (_officialSite) {
      final current = page ?? 1;
      final lists = await Future.wait([
        _list('galleries', {'page': '$current'}),
        if (current == 1) _list('galleries/popular', {}),
      ]);
      final latest = lists.first;
      if (latest.error) return Res.fromErrorRes(latest);
      return Res(
          NhentaiHomePageData(
              current == 1 ? lists.last.dataOrNull ?? [] : [], latest.data)
            ..page = current,
          subData: latest.subData);
    }
    var url = baseUrl;
    if (page != null && page != 1) {
      url = "$url?page=$page";
    }
    var res = await get(url);
    if (res.error) {
      return Res.fromErrorRes(res);
    }
    try {
      var document = parse(res.data);
      List<Element> popularDoms;
      if (url == baseUrl) {
        popularDoms = document.querySelectorAll(
            "div.container.index-container.index-popular > div.gallery");
      } else {
        popularDoms = const [];
      }
      var latest = document
          .querySelectorAll("div.container.index-container > div.gallery");

      return Res(NhentaiHomePageData(
        removeNullValue(List.generate(
            popularDoms.length, (index) => parseComic(popularDoms[index]))),
        removeNullValue(List.generate(latest.length - popularDoms.length,
            (index) => parseComic(latest[index + popularDoms.length]))),
      ));
    } catch (e, s) {
      LogManager.addLog(LogLevel.error, "Data Analyse", "$e\n$s");
      return Res(null, errorMessage: "Failed to Parse Data: $e");
    }
  }

  Future<Res<bool>> loadMoreHomePageData(NhentaiHomePageData data) async {
    if (_officialSite) {
      final next = await getHomePage(data.page + 1);
      if (next.error) return Res.fromErrorRes(next);
      data.latest.addAll(next.data.latest);
      data.page++;
      return const Res(true);
    }
    var res = await get("$baseUrl?page=${data.page + 1}");
    if (res.error) {
      return Res.fromErrorRes(res);
    }
    try {
      var document = parse(res.data);

      var latest = document.querySelectorAll("div.gallery");

      data.latest.addAll(removeNullValue(
          List.generate(latest.length, (index) => parseComic(latest[index]))));

      data.page++;

      return const Res(true);
    } catch (e, s) {
      LogManager.addLog(LogLevel.error, "Data Analyse", "$e\n$s");
      return Res(null, errorMessage: "Failed to Parse Data: $e");
    }
  }

  Future<Res<List<NhentaiComicBrief>>> search(String keyword, int page,
      [NhentaiSort sort = NhentaiSort.recent]) async {
    if (appdata.searchHistory.contains(keyword)) {
      appdata.searchHistory.remove(keyword);
    }
    appdata.searchHistory.add(keyword);
    appdata.writeHistory();
    if (_officialSite)
      return _list(
          'search', {'query': keyword, 'page': '$page', 'sort': sort.apiValue});
    var res = await get(
        "$baseUrl/search/?q=${Uri.encodeComponent(keyword)}&page=$page${sort.value}");
    if (res.error) {
      return Res.fromErrorRes(res);
    }
    try {
      var document = parse(res.data);

      var comicDoms = document.querySelectorAll("div.gallery");

      var results = document.querySelector("div#content > h1")?.text ?? "";

      Future.microtask(() {
        try {
          StateController.find<PreSearchController>().update();
        } catch (e) {
          //
        }
      });

      if (comicDoms.isEmpty) {
        return const Res([], subData: 0);
      }

      return Res(
          removeNullValue(List.generate(
              comicDoms.length, (index) => parseComic(comicDoms[index]))),
          subData: ((int.tryParse(results.nums) ?? comicDoms.length * page) /
                  comicDoms.length)
              .ceil());
    } catch (e, s) {
      LogManager.addLog(LogLevel.error, "Data Analyse", "$e\n$s");
      return Res(null, errorMessage: "Failed to Parse Data: $e");
    }
  }

  Future<Res<NhentaiComic>> getComicInfo(String id) async {
    if (_officialSite && id.isNotEmpty) {
      final api = await _getGallery(id);
      if (api.error) return Res.fromErrorRes(api);
      try {
        return Res(parser.apiDetails(api.data, id));
      } catch (_) {
        return const Res.error('NH 详情格式有变，无法解析');
      }
    }
    Res<String> res;
    if (id == "") {
      res = await get("$baseUrl/random/");
      if (res.error) {
        return Res.fromErrorRes(res);
      }
    } else {
      res = await get("$baseUrl/g/$id/");
    }
    if (res.error) {
      return Res.fromErrorRes(res);
    }
    try {
      return Res(parser.details(res.data, id, logged: logged));
    } catch (e, stack) {
      LogManager.addLog(LogLevel.error, 'Data Analyse', '$e\n$stack');
      return Res.error('Failed to Parse Data: $e');
    }
  }

  Future<Res<List<NhentaiComment>>> getComments(String id) async {
    var res = await get("$baseUrl/api/gallery/$id/comments");
    if (res.error) {
      return Res.fromErrorRes(res);
    }
    try {
      var json = const JsonDecoder().convert(res.data);
      var comments = <NhentaiComment>[];
      for (var c in json) {
        comments.add(NhentaiComment(
            c["poster"]["username"],
            "https://i3.nhentai.net/${c["poster"]["avatar_url"]}",
            c["body"],
            c["post_date"]));
      }
      return Res(comments);
    } catch (e, s) {
      LogManager.addLog(LogLevel.error, "Data Analyse", "$e\n$s");
      return Res(null, errorMessage: "Failed to Parse Data: $e");
    }
  }

  Future<Res<List<String>>> getImages(String id) async {
    if (_officialSite) {
      final api = await _getGallery(id);
      if (!api.error) {
        try {
          return Res(parser.apiImages(api.data));
        } catch (e) {
          _galleryCache.remove(id);
          Log.error('nhentai', 'Gallery image API parse failed: $e');
        }
      }
    }
    var res = await get("$baseUrl/g/$id/1/");
    if (res.error) {
      return Res.fromErrorRes(res);
    }
    try {
      if (_officialSite) {
        return Res(parser.embeddedImages(res.data));
      } else if (baseUrl.contains("xxx")) {
        var document = parse(res.data);
        for (var element in document.querySelectorAll("img")) {
          if (!(element.attributes["data-cfsrc"] ??
                  element.attributes["src"] ??
                  "logo")
              .contains("logo")) {
            var splits =
                (element.attributes["data-cfsrc"] ?? element.attributes["src"])!
                    .split("/");
            String imageUrl = splits.sublist(0, splits.length - 1).join("/");
            var images = <String>[];
            final pages =
                int.parse(document.querySelector("span.num-pages")!.text);
            for (int i = 1; i <= pages; i++) {
              images.add("$imageUrl/$i.jpg");
            }
            return Res(images);
          }
        }
        throw StateError("Failed to get images");
      } else {
        throw UnimplementedError();
      }
    } catch (e, s) {
      LogManager.addLog(LogLevel.error, "Data Analyse", "$e\n$s");
      return Res(null, errorMessage: "Failed to Parse Data: $e");
    }
  }

  // 一页 25 个
  Future<Res<List<NhentaiComicBrief>>> getFavorites(int page) async {
    if (!logged) {
      return const Res(null, errorMessage: "login required");
    }
    if (_officialSite)
      return _list('favorites', {'page': '$page'}, account: true);
    var res = await get("$baseUrl/favorites/?page=$page");
    if (res.error) {
      return Res.fromErrorRes(res);
    }
    try {
      var document = parse(res.data);
      var comics = document.querySelectorAll("div.gallery");
      var lastPagination = document
          .querySelector("section.pagination > a.last")
          ?.attributes["href"]
          ?.nums;
      return Res(
          removeNullValue(List.generate(
              comics.length, (index) => parseComic(comics[index]))),
          subData: lastPagination == null ? 1 : int.parse(lastPagination));
    } catch (e, s) {
      LogManager.addLog(LogLevel.error, "Data Analyse", "$e\n$s");
      return Res(null, errorMessage: "Failed to Parse Data: $e");
    }
  }

  Future<Res<bool>> favoriteComic(String id, String token) async {
    if (_officialSite) {
      final result =
          await _api('galleries/$id/favorite', account: true, method: 'POST');
      if (result.error) return Res.fromErrorRes(result);
      _galleryCache.remove(id);
      return const Res(true);
    }
    var res = await post("$baseUrl/api/gallery/$id/favorite", null, {
      "Referer": "$baseUrl/g/$id",
      "X-Csrftoken": token,
      "X-Requested-With": "XMLHttpRequest"
    });
    if (res.error) {
      return Res.fromErrorRes(res);
    } else {
      return const Res(true);
    }
  }

  Future<Res<bool>> unfavoriteComic(String id, String token) async {
    if (_officialSite) {
      final result =
          await _api('galleries/$id/favorite', account: true, method: 'DELETE');
      if (result.error) return Res.fromErrorRes(result);
      _galleryCache.remove(id);
      return const Res(true);
    }
    var res = await post("$baseUrl/api/gallery/$id/unfavorite", null, {
      "Referer": "$baseUrl/g/$id",
      "X-Csrftoken": token,
      "X-Requested-With": "XMLHttpRequest"
    });
    if (res.error) {
      return Res.fromErrorRes(res);
    } else {
      return const Res(true);
    }
  }

  Future<Res<List<NhentaiComicBrief>>> getCategoryComics(
      String path, int page, NhentaiSort sort) async {
    if (_officialSite) {
      final parts = path.split('/');
      if (parts.length == 3) {
        return _list('search', {
          'query': '${parts[1]}:${parts[2]}',
          'page': '$page',
          'sort': sort.apiValue
        });
      }
    }
    var param = switch (sort) {
      NhentaiSort.recent => '/',
      NhentaiSort.popularToday => '/popular-today',
      NhentaiSort.popularWeek => '/popular-week',
      NhentaiSort.popularMonth => '/popular-month',
      NhentaiSort.popularAll => '/popular'
    };
    var res = await get("$baseUrl$path$param?page=$page");
    if (res.error) {
      return Res.fromErrorRes(res);
    }
    try {
      var document = parse(res.data);

      var comicDoms = document.querySelectorAll("div.gallery");

      var results = document.querySelector("div#content > h1")?.text ?? "";

      Future.microtask(() {
        try {
          StateController.find<PreSearchController>().update();
        } catch (e) {
          //
        }
      });

      if (comicDoms.isEmpty) {
        return const Res([], subData: 0);
      }

      return Res(
          removeNullValue(List.generate(
              comicDoms.length, (index) => parseComic(comicDoms[index]))),
          subData: ((int.tryParse(results.nums) ?? comicDoms.length * page) /
                  comicDoms.length)
              .ceil());
    } catch (e, s) {
      LogManager.addLog(LogLevel.error, "Data Analyse", "$e\n$s");
      return Res(null, errorMessage: "Failed to Parse Data: $e");
    }
  }
}

enum NhentaiSort {
  recent(""),
  popularToday("&sort=popular-today"),
  popularWeek("&sort=popular-week"),
  popularMonth("&sort=popular-month"),
  popularAll("&sort=popular");

  final String value;

  String get apiValue => value.isEmpty ? 'date' : value.substring(6);

  const NhentaiSort(this.value);

  static NhentaiSort fromValue(String value) {
    switch (value) {
      case "":
        return NhentaiSort.recent;
      case "&sort=popular-today":
        return NhentaiSort.popularToday;
      case "&sort=popular-week":
        return NhentaiSort.popularWeek;
      case "&sort=popular-month":
        return NhentaiSort.popularMonth;
      case "&sort=popular":
        return NhentaiSort.popularAll;
      default:
        return NhentaiSort.recent;
    }
  }
}
