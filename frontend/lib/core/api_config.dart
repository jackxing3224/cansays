import 'package:flutter/foundation.dart';

import 'web_origin_stub.dart' if (dart.library.js_interop) 'web_origin_web.dart' as web_origin;

/// Resolves the backend API base URL for every platform.
///
/// Override at build/run time with:
///   flutter run --dart-define=API_BASE_URL=http://127.0.0.1:8000/api/v1
/// Production web (served behind Nginx or the local preview proxy) uses the
/// default relative `/api/v1`, resolved against `window.location.origin`.
class ApiConfig {
  static const String _envBase = String.fromEnvironment('API_BASE_URL', defaultValue: '');

  static String _trim(String value) => value.replaceAll(RegExp(r'/+$'), '');

  static String get baseUrl {
    if (_envBase.isNotEmpty) {
      if (_envBase.startsWith('http://') || _envBase.startsWith('https://')) {
        return _trim(_envBase);
      }
      final relative = _envBase.startsWith('/') ? _envBase : '/$_envBase';
      final origin = kIsWeb ? web_origin.currentOrigin() : '';
      return '${_trim(origin)}$relative';
    }
    if (kIsWeb) {
      return '${_trim(web_origin.currentOrigin())}/api/v1';
    }
    if (defaultTargetPlatform == TargetPlatform.android) {
      return 'http://10.0.2.2:8000/api/v1';
    }
    return 'http://127.0.0.1:8000/api/v1';
  }

  static Uri uri(String path, [Map<String, dynamic>? query]) {
    final base = Uri.parse('${_trim(baseUrl)}/');
    final normalized = path.startsWith('/') ? path.substring(1) : path;
    var uri = base.resolve(normalized);
    if (query != null) {
      final filtered = <String, String>{};
      query.forEach((key, value) {
        if (value == null) return;
        final text = '$value';
        if (text.isEmpty) return;
        filtered[key] = text;
      });
      if (filtered.isNotEmpty) {
        uri = uri.replace(queryParameters: filtered);
      }
    }
    return uri;
  }

  static String streamUrl(String infoHash, int fileIndex) =>
      '${_trim(baseUrl)}/stream/$infoHash/$fileIndex';

  static String torrentDownloadUrl(String infoHash) =>
      '${_trim(baseUrl)}/torrents/$infoHash/torrent';

  static String fileDownloadUrl(String infoHash, int fileIndex) =>
      '${_trim(baseUrl)}/download/$infoHash/$fileIndex';
}
