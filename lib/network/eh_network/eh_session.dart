import 'package:html/parser.dart' as html;

const ehSessionKeys = {'ipb_member_id', 'ipb_pass_hash', 'igneous', 'star'};

Map<String, String> parseEhCookieText(String input) {
  final values = <String, String>{};
  final raw = input
      .trim()
      .replaceFirst(RegExp(r'^Cookie:\s*', caseSensitive: false), '');
  for (final part in raw.split(RegExp(r'[;\r\n]+'))) {
    final pair = RegExp(r'^\s*([\w]+)\s*[:=]\s*(.*?)\s*$').firstMatch(part);
    if (pair == null || !ehSessionKeys.contains(pair[1])) continue;
    values[pair[1]!] = pair[2]!;
  }
  return normalizeEhCookies(values);
}

Map<String, String> normalizeEhCookies(Map<String, String> values) {
  final result = <String, String>{};
  for (final key in ehSessionKeys) {
    final value =
        values[key]?.trim().replaceFirst(RegExp(r'[\\。]+$'), '').trim();
    if (value == null || value.isEmpty) continue;
    if (!RegExp(r'^[\x21-\x7e]+$').hasMatch(value) ||
        value.contains(RegExp(r'[;,"\\]'))) {
      throw const FormatException('Cookie 格式有误，请检查分隔符');
    }
    result[key] = value;
  }
  if (!RegExp(r'^\d+$').hasMatch(result['ipb_member_id'] ?? '') ||
      !result.containsKey('ipb_pass_hash')) {
    throw const FormatException('请填写有效的 ipb_member_id 和 ipb_pass_hash');
  }
  return result;
}

String? ehForumUser(String page, String memberId) {
  for (final link in html.parse(page).querySelectorAll('#userlinks a[href]')) {
    final uri = Uri.tryParse(link.attributes['href']!);
    if (uri?.queryParameters['showuser'] == memberId &&
        link.text.trim().isNotEmpty) {
      return link.text.trim();
    }
  }
  return null;
}

bool isEhFavoritesPage(String page) =>
    html.parse(page).querySelector('div.fp, form#favform') != null;
