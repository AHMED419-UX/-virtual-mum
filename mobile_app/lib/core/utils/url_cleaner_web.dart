import 'dart:js_interop';

@JS('window.history.replaceState')
external void _historyReplaceState(JSAny? data, String title, String url);

@JS('window.location.pathname')
external String get _locationPathname;

void clearAuthQueryParams() {
  final path = _locationPathname.isEmpty ? '/' : _locationPathname;
  _historyReplaceState(null, '', path);
}
