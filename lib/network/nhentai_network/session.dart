const nhTokenNames = [
  'access_token',
  '__Secure-access_token',
  '__Host-access_token'
];
const nhSessionNames = [...nhTokenNames, 'sessionid'];
const nhCookieNames = [...nhSessionNames, 'csrftoken', 'XSRF-TOKEN'];

bool hasNhSession(Map<String, String> cookies) =>
    nhSessionNames.any((name) => cookies[name]?.isNotEmpty == true);

String? nhAccessToken(Map<String, String> cookies) {
  for (final name in nhTokenNames) {
    final value = cookies[name];
    if (value != null && value.isNotEmpty) return value;
  }
  return null;
}
