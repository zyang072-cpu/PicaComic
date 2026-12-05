import 'package:flutter/widgets.dart';
import 'package:pica_comic/comic_source/built_in/pixiv.dart';
import 'package:pica_comic/comic_source/comic_source.dart';
import 'package:pica_comic/components/components.dart';
import '../foundation/app.dart';
import '../pages/comic_page.dart';
import '../pages/ehentai/eh_gallery_page.dart';
import '../pages/hitomi/hitomi_comic_page.dart';
import '../pages/nhentai/comic_page.dart';

Widget? comicPageForLink(Uri uri) {
  if ((uri.scheme != 'http' && uri.scheme != 'https') ||
      uri.userInfo.isNotEmpty) return null;
  final path = uri.path;
  switch (uri.host) {
    case 'pixiv.net':
    case 'www.pixiv.net':
      final id = path == '/member_illust.php'
          ? uri.queryParameters['illust_id']
          : RegExp(r'^/(?:[a-z]{2}(?:-[a-zA-Z]{2})?/)?(?:artworks|i)/(\d+)/?$')
              .firstMatch(path)?[1];
      if (id != null && RegExp(r'^\d+$').hasMatch(id)) {
        return ComicPage(sourceKey: pixivSourceKey, id: id);
      }
    case 'e-hentai.org':
    case 'exhentai.org':
      if (RegExp(r'^/g/\d+/[A-Za-z0-9]+/?$').hasMatch(path)) {
        return EhGalleryPage.fromLink('https://${uri.host}$path');
      }
    case 'nhentai.net':
      final id = RegExp(r'^/g/(\d+)(?:/\d+)?/?$').firstMatch(path)?[1];
      if (id != null) return NhentaiComicPage(id);
    case 'hitomi.la':
      if (RegExp(r'^/(?:doujinshi|cg|manga)/[^/]+\.html$').hasMatch(path)) {
        return HitomiComicPage.fromLink('https://${uri.host}$path');
      }
  }
  return null;
}

bool canHandle(String text) {
  final uri = Uri.tryParse(text.trim());
  return uri != null && comicPageForLink(uri) != null;
}

bool handleAppLinks(Uri uri,
    {bool showMessageWhenError = true,
    BuildContext? from,
    bool replace = false}) {
  final page = comicPageForLink(uri);
  if (page == null) return false;
  if (page is ComicPage && ComicSource.find(page.sourceKey) == null) {
    if (showMessageWhenError) showToast(message: '请先在漫画源设置中启用 Pixiv');
    return false;
  }
  final context = from ?? App.mainNavigatorKey?.currentContext;
  if (context == null || !context.mounted) return false;
  if (replace) {
    context.off(() => page);
  } else {
    context.to(() => page);
  }
  return true;
}
