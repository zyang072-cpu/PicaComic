import 'package:flutter_test/flutter_test.dart';
import 'package:pica_comic/network/eh_network/eh_session.dart';
import 'package:pica_comic/network/nhentai_network/session.dart';
import 'package:pica_comic/network/nhentai_network/parser.dart';

void main() {
  test('EH accepts multiline exports, Markdown breaks and Chinese punctuation',
      () {
    final cookies = parseEhCookieText(
        'ipb_member_id: 1234\\\r\nipb_pass_hash: fake\\\nigneous: sample。');
    expect(cookies, {
      'ipb_member_id': '1234',
      'ipb_pass_hash': 'fake',
      'igneous': 'sample'
    });
  });
  test('EH accepts raw Cookie headers, retaining equals in values', () {
    final cookies = parseEhCookieText(
        'Cookie: ipb_member_id=123; ipb_pass_hash=fake==; tracking=other');
    expect(cookies, {'ipb_member_id': '123', 'ipb_pass_hash': 'fake=='});
  });
  test('EH requires both credentials and rejects invalid cookie characters',
      () {
    expect(() => parseEhCookieText('ipb_member_id=123'), throwsFormatException);
    expect(
        () => normalizeEhCookies(
            {'ipb_member_id': '123', 'ipb_pass_hash': 'a\nb'}),
        throwsFormatException);
  });
  test('EH verifies the matching member link or a favorites page', () {
    const markup =
        '<div id="userlinks"><a href="?showuser=123">Synthetic</a></div>';
    expect(ehForumUser(markup, '123'), 'Synthetic');
    expect(ehForumUser(markup, '999'), isNull);
    expect(isEhFavoritesPage('<title>Login</title>'), isFalse);
    expect(isEhFavoritesPage('<div class="fp"></div>'), isTrue);
  });
  test(
      'NH accepts current and legacy credentials but ignores guest anti-CSRF cookies',
      () {
    expect(hasNhSession({'XSRF-TOKEN': 'sample'}), isFalse);
    expect(hasNhSession({'sessionid': 'sample'}), isTrue);
    expect(nhAccessToken({'__Host-access_token': 'sample'}), 'sample');
    expect(hasNhSession({'access_token': ''}), isFalse);
  });
  test('NH parses the v2 list shape used by home, search and favorites', () {
    final parser = NhentaiParser('https://nhentai.net');
    final entry = parser.apiBriefs([
      {
        'id': 42,
        'english_title': 'Test',
        'thumbnail': '/galleries/12/thumb.webp',
        'tag_ids': [29963]
      }
    ]).single;
    expect(entry.id, '42');
    expect(entry.lang, '中文');
    expect(entry.cover, 'https://t.nhentai.net/galleries/12/thumb.webp');
    expect(() => parser.apiBriefs({'error': 'failed'}), throwsFormatException);
  });
}
