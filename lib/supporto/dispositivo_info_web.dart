import 'dart:js_interop';

@JS('navigator.userAgent')
external JSString? get _userAgent;

String descrizioneDispositivo() {
  final userAgent = _userAgent?.toDart.trim() ?? '';
  if (userAgent.contains('Edg/')) return 'Web · Edge';
  if (userAgent.contains('Chrome/')) return 'Web · Chrome';
  if (userAgent.contains('Firefox/')) return 'Web · Firefox';
  if (userAgent.contains('Safari/') && !userAgent.contains('Chrome/')) {
    return 'Web · Safari';
  }
  return 'Web · Browser';
}
