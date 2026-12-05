import 'dart:convert';
import 'package:html/dom.dart';
import 'package:html/parser.dart' as html;
import 'models.dart';
import 'tags.dart';

/// Response parsing is independent of cookies, widgets and network state.
class NhentaiParser {
  NhentaiParser(this.baseUrl);
  final String baseUrl;

  String imageUrl(String? value, {bool thumbnail = true}) {
    if (value == null || value.trim().isEmpty) return '';
    value = value.trim();
    if (value.startsWith('//')) return 'https:$value';
    final uri = Uri.tryParse(value);
    if (uri != null && uri.hasScheme) {
      return uri.scheme == 'https' || uri.scheme == 'http' ? value : '';
    }
    if (value.startsWith('/galleries/') || value.startsWith('galleries/')) {
      final host = thumbnail ? 't.nhentai.net' : 'i.nhentai.net';
      final path = value.replaceFirst(RegExp(r'^/'), '');
      return 'https://$host/$path';
    }
    return Uri.parse(baseUrl).resolve(value).toString();
  }

  String _image(Element? element) {
    if (element == null) return '';
    for (final key in ['data-src', 'data-cfsrc', 'src']) {
      final value = element.attributes[key];
      if (value != null && value.isNotEmpty && !value.startsWith('data:')) {
        return imageUrl(value);
      }
    }
    return '';
  }

  NhentaiComicBrief brief(Element element) {
    final link = element.querySelector('a[href*="/g/"]');
    final id = RegExp(r'/g/(\d+)')
        .firstMatch(link?.attributes['href'] ?? '')
        ?.group(1);
    final title = element.querySelector('.caption')?.text.trim() ??
        element.querySelector('img')?.attributes['alt'] ??
        '';
    final cover = _image(element.querySelector('img'));
    if (id == null || title.isEmpty || cover.isEmpty) {
      throw const FormatException('Incomplete nhentai gallery entry');
    }
    final ids = (element.attributes['data-tags'] ?? '').split(RegExp(r'\s+'));
    final classes = element.classes;
    final language = ids.contains('12227') || classes.contains('lang-gb')
        ? 'English'
        : ids.contains('6346') || classes.contains('lang-jp')
            ? '日本語'
            : ids.contains('29963') || classes.contains('lang-cn')
                ? '中文'
                : 'Unknown';
    return NhentaiComicBrief(title, cover, id, language,
        ids.map((id) => nhentaiTags[id]).whereType<String>().toList());
  }

  List<NhentaiComicBrief> apiBriefs(dynamic items) {
    if (items is! List) throw const FormatException('Invalid gallery list');
    return items.map((item) {
      if (item is! Map || item['id'] == null)
        throw const FormatException('Missing gallery ID');
      final ids =
          (item['tag_ids'] as List? ?? []).map((e) => e.toString()).toList();
      final title = item['english_title'] ??
          item['japanese_title'] ??
          item['id'].toString();
      final language = ids.contains('29963')
          ? '中文'
          : ids.contains('6346')
              ? '日本語'
              : ids.contains('12227')
                  ? 'English'
                  : 'Unknown';
      return NhentaiComicBrief(
          title,
          imageUrl(item['thumbnail']),
          item['id'].toString(),
          language,
          ids.map((id) => nhentaiTags[id]).whereType<String>().toList());
    }).toList();
  }

  NhentaiComic details(String body, String id, {bool logged = false}) {
    final document = html.parse(body);
    if (id.isEmpty) {
      id = RegExp(r'\d+')
              .firstMatch(document.querySelector('#gallery_id')?.text ?? '')
              ?.group(0) ??
          '';
    }
    final title = document.querySelector('h1.title')?.text.trim() ?? '';
    final cover = _image(document.querySelector('#cover img'));
    if (id.isEmpty || title.isEmpty || cover.isEmpty) {
      throw const FormatException(
          'Gallery details are missing; the site may require browser verification');
    }
    final tags = <String, List<String>>{};
    for (final field in document.querySelectorAll('.tag-container')) {
      final label = field.nodes
          .whereType<Text>()
          .map((n) => n.text)
          .join()
          .trim()
          .replaceAll(':', '');
      final names = field
          .querySelectorAll('span.name')
          .map((e) => e.text.trim())
          .where((s) => s.isNotEmpty)
          .toList();
      if (label.isNotEmpty && names.isNotEmpty) tags[label] = names;
    }
    final related = <NhentaiComicBrief>[];
    for (final entry in document.querySelectorAll('div.gallery')) {
      try {
        related.add(brief(entry));
      } on FormatException {
        // Adverts and incomplete recommendation cards are not galleries.
      }
    }
    final favoriteText = document.querySelector('#favorite .text')?.text.trim();
    final token = RegExp(r'''csrf_token\s*:\s*["']([^"']+)''')
            .firstMatch(body)
            ?.group(1) ??
        '';
    return NhentaiComic(
        id,
        title,
        document.querySelector('h2.title')?.text.trim() ?? '',
        cover,
        tags,
        logged && favoriteText != null && favoriteText != 'Favorite',
        document
            .querySelectorAll('a.gallerythumb img')
            .map(_image)
            .where((s) => s.isNotEmpty)
            .toList(),
        related,
        token);
  }

  Map<String, dynamic> galleryJson(String body) {
    final data = jsonDecode(body);
    if (data is! Map<String, dynamic> || data['id'] == null) {
      throw const FormatException('Invalid nhentai gallery response');
    }
    return data;
  }

  NhentaiComic apiDetails(Map<String, dynamic> data, String id) {
    final titles = data['title'];
    if (titles is! Map) throw const FormatException('Gallery title is missing');
    final title = titles['pretty'] ?? titles['english'] ?? titles['japanese'];
    final coverData = data['cover'] ?? data['thumbnail'];
    final cover = imageUrl(
        coverData is Map ? coverData['path'] as String? : coverData as String?);
    if (title is! String || title.isEmpty || cover.isEmpty) {
      throw const FormatException('Incomplete nhentai gallery metadata');
    }
    final tags = <String, List<String>>{};
    for (final tag in (data['tags'] as List? ?? const [])) {
      if (tag is Map && tag['name'] is String) {
        final name = (tag['type'] ?? 'tag').toString();
        final label = const {
              'artist': 'Artists',
              'group': 'Groups',
              'parody': 'Parodies',
              'character': 'Characters',
              'tag': 'Tags',
              'language': 'Languages',
              'category': 'Categories',
            }[name] ??
            'Tags';
        (tags[label] ??= []).add(tag['name']);
      }
    }
    if (data['num_pages'] is num) {
      tags['Pages'] = [data['num_pages'].toString()];
    }
    final thumbnails = <String>[];
    for (final page in (data['pages'] as List? ?? const [])) {
      if (page is Map) {
        final url = imageUrl(page['thumbnail'] as String?);
        if (url.isNotEmpty) thumbnails.add(url);
      }
    }
    return NhentaiComic(
        id,
        title,
        (titles['japanese'] ?? titles['english'] ?? '').toString(),
        cover,
        tags,
        data['is_favorited'] == true,
        thumbnails,
        apiBriefs(data['related'] ?? []),
        '');
  }

  List<String> apiImages(Map<String, dynamic> data) {
    final pages = data['pages'];
    if (pages is List && pages.isNotEmpty) {
      return pages.map((page) {
        final url = imageUrl(page is Map ? page['path'] as String? : null,
            thumbnail: false);
        if (url.isEmpty) {
          throw const FormatException('Gallery page URL is missing');
        }
        return url;
      }).toList();
    }
    final mediaId = data['media_id'];
    final images = data['images'];
    final legacyPages = images is Map ? images['pages'] : null;
    if (mediaId == null || legacyPages is! List || legacyPages.isEmpty) {
      throw const FormatException('Gallery pages are missing');
    }
    return List.generate(legacyPages.length, (index) {
      final type = legacyPages[index]['t'];
      final extension = const {
        'j': 'jpg',
        'p': 'png',
        'g': 'gif',
        'w': 'webp',
        'a': 'avif'
      }[type];
      if (extension == null) {
        throw FormatException('Unsupported gallery image type: $type');
      }
      final page = index + 1;
      return 'https://i.nhentai.net/galleries/$mediaId/$page.$extension';
    });
  }

  List<String> embeddedImages(String body) {
    for (final script in html.parse(body).querySelectorAll('script')) {
      final match = RegExp(r'window\._gallery\s*=\s*').firstMatch(script.text);
      if (match == null) continue;
      var value = script.text.substring(match.end).trimLeft();
      if (value.startsWith('JSON.parse(')) {
        value = value.substring('JSON.parse('.length).trimLeft();
        if (!value.startsWith('"')) {
          throw const FormatException('Invalid embedded gallery JSON');
        }
        var escaped = false;
        for (var i = 1; i < value.length; i++) {
          if (!escaped && value[i] == '"') {
            return apiImages(
                galleryJson(jsonDecode(value.substring(0, i + 1)) as String));
          }
          if (!escaped && value[i] == r'\') {
            escaped = true;
          } else {
            escaped = false;
          }
        }
      } else if (value.startsWith('{')) {
        var depth = 0;
        var inString = false;
        var escaped = false;
        for (var i = 0; i < value.length; i++) {
          final char = value[i];
          if (!escaped && char == '"') inString = !inString;
          if (!inString) {
            if (char == '{') depth++;
            if (char == '}' && --depth == 0) {
              return apiImages(galleryJson(value.substring(0, i + 1)));
            }
          }
          if (inString && !escaped && char == r'\') {
            escaped = true;
          } else {
            escaped = false;
          }
        }
      }
    }
    throw const FormatException('No supported gallery data found');
  }
}
