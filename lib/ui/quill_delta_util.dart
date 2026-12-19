import 'dart:convert';

String testoDaDelta(Object? valore) {
  if (valore is Map && valore['ops'] is List) {
    return (valore['ops'] as List).whereType<Map>().map((op) => op['insert']?.toString() ?? '').join();
  }
  final testo = valore?.toString() ?? '';
  try {
    final json = jsonDecode(testo);
    if (json is Map && json['ops'] is List) return testoDaDelta(json);
  } catch (_) {}
  return testo.replaceAll(RegExp(r'<[^>]*>'), ' ');
}
