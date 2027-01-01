import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'api_config.dart';
import 'models.dart';

class ApiException implements Exception {
  ApiException(
    this.statusCode,
    this.code,
    this.message, {
    this.fields = const [],
    this.retryAfter,
    this.attemptsLeft,
  });

  final int statusCode;
  final String code;
  final String message;
  final List<Map<String, dynamic>> fields;
  final int? retryAfter;
  final int? attemptsLeft;

  bool get isNetworkError => statusCode == 0;
  bool get isUnauthorized => statusCode == 401;

  @override
  String toString() => 'ApiException($statusCode, $code, $message)';
}

class FavoriteState {
  const FavoriteState({required this.isFavorite, required this.favoriteCount});
  final bool isFavorite;
  final int favoriteCount;

  factory FavoriteState.fromJson(Map<String, dynamic> json) => FavoriteState(
        isFavorite: json['is_favorite'] == true,
        favoriteCount: (json['favorite_count'] as num?)?.toInt() ?? 0,
      );
}

class ApiClient {
  ApiClient({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  Future<dynamic> _request(
    String method,
    String path, {
    Map<String, dynamic>? query,
    Object? body,
    String? token,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final uri = ApiConfig.uri(path, query);
    final headers = <String, String>{
      'Accept': 'application/json',
      if (body != null) 'Content-Type': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
    http.Response response;
    try {
      late Future<http.Response> future;
      switch (method) {
        case 'POST':
          future = _client.post(uri, headers: headers, body: body == null ? null : jsonEncode(body));
        case 'PATCH':
          future = _client.patch(uri, headers: headers, body: body == null ? null : jsonEncode(body));
        case 'DELETE':
          future = _client.delete(uri, headers: headers, body: body == null ? null : jsonEncode(body));
        default:
          future = _client.get(uri, headers: headers);
      }
      response = await future.timeout(timeout);
    } on TimeoutException {
      throw ApiException(0, 'NETWORK_TIMEOUT', 'Request timed out');
    } catch (_) {
      throw ApiException(0, 'NETWORK_ERROR', 'Unable to reach the server');
    }

    dynamic decoded;
    if (response.bodyBytes.isNotEmpty) {
      try {
        decoded = jsonDecode(utf8.decode(response.bodyBytes));
      } catch (_) {
        decoded = null;
      }
    }

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return decoded;
    }

    final errorMap = decoded is Map && decoded['error'] is Map
        ? Map<String, dynamic>.from(decoded['error'] as Map)
        : <String, dynamic>{};
    final retryHeader = int.tryParse(response.headers['retry-after'] ?? '');
    final retryAfter = (errorMap['retry_after'] as num?)?.toInt() ?? retryHeader;
    final attemptsLeft = (errorMap['attempts_left'] as num?)?.toInt();
    final fields = <Map<String, dynamic>>[];
    if (errorMap['fields'] is List) {
      for (final item in errorMap['fields'] as List) {
        fields.add(Map<String, dynamic>.from(item as Map));
      }
    }
    throw ApiException(
      response.statusCode,
      (errorMap['code'] ?? 'HTTP_ERROR').toString(),
      (errorMap['message'] ?? 'Request failed (${response.statusCode})').toString(),
      fields: fields,
      retryAfter: retryAfter,
      attemptsLeft: attemptsLeft,
    );
  }

  Map<String, dynamic> _map(dynamic value) =>
      value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};

  // ------------------------------------------------------------------- auth
  Future<SendCodeResult> sendCode({required String email, required String purpose, String? locale}) async {
    final data = await _request('POST', 'auth/send-code', body: {
      'email': email,
      'purpose': purpose,
      'locale': ?locale,
    });
    return SendCodeResult.fromJson(_map(data));
  }

  Future<AuthResult> register({
    required String email,
    required String code,
    required String password,
    String? nickname,
    String? locale,
  }) async {
    final data = await _request('POST', 'auth/register', body: {
      'email': email,
      'code': code,
      'password': password,
      if (nickname != null && nickname.trim().isNotEmpty) 'nickname': nickname.trim(),
      'locale': ?locale,
    });
    return AuthResult.fromJson(_map(data));
  }

  Future<AuthResult> login({required String email, required String password}) async {
    final data = await _request('POST', 'auth/login', body: {'email': email, 'password': password});
    return AuthResult.fromJson(_map(data));
  }

  Future<AuthResult> loginWithCode({required String email, required String code}) async {
    final data = await _request('POST', 'auth/login-code', body: {'email': email, 'code': code});
    return AuthResult.fromJson(_map(data));
  }

  Future<void> resetPassword({required String email, required String code, required String newPassword}) async {
    await _request('POST', 'auth/reset-password', body: {
      'email': email,
      'code': code,
      'new_password': newPassword,
    });
  }

  Future<MeResult> me(String token) async {
    final data = await _request('GET', 'auth/me', token: token);
    return MeResult.fromJson(_map(data));
  }

  Future<UserModel> updateProfile(String token, {String? nickname, String? locale}) async {
    final data = await _request('PATCH', 'auth/me', token: token, body: {
      'nickname': ?nickname,
      'locale': ?locale,
    });
    return UserModel.fromJson(_map(data));
  }

  Future<void> changePassword(String token, {required String currentPassword, required String newPassword}) async {
    await _request('POST', 'auth/change-password', token: token, body: {
      'current_password': currentPassword,
      'new_password': newPassword,
    });
  }

  Future<void> logout(String token) async {
    try {
      await _request('POST', 'auth/logout', token: token, timeout: const Duration(seconds: 6));
    } catch (_) {
      // Signing out locally must work even if the server is unreachable.
    }
  }

  // ---------------------------------------------------------------- catalog
  Future<TorrentPage> listTorrents({
    String? q,
    String? category,
    String sort = 'relevance',
    int page = 1,
    int pageSize = 20,
    String? token,
  }) async {
    final data = await _request('GET', 'torrents', token: token, query: {
      'q': q,
      'category': category,
      'sort': sort,
      'page': page,
      'page_size': pageSize,
    });
    return TorrentPage.fromJson(_map(data));
  }

  Future<TorrentDetailModel> getTorrent(String infoHash, {String? token}) async {
    final data = await _request('GET', 'torrents/$infoHash', token: token);
    return TorrentDetailModel.fromJson(_map(data));
  }

  Future<CatalogStats> getStats() async {
    final data = await _request('GET', 'stats');
    return CatalogStats.fromJson(_map(data));
  }

  Future<void> track(String infoHash, String action, {String? token}) async {
    try {
      await _request(
        'POST',
        'torrents/$infoHash/track',
        token: token,
        body: {'action': action},
        timeout: const Duration(seconds: 8),
      );
    } catch (_) {
      // Analytics are best-effort; never block the user's action on them.
    }
  }

  // -------------------------------------------------------------- favorites
  Future<FavoritesPage> getFavorites(String token, {int page = 1, int pageSize = 20}) async {
    final data = await _request('GET', 'favorites', token: token, query: {'page': page, 'page_size': pageSize});
    return FavoritesPage.fromJson(_map(data));
  }

  Future<FavoriteState> addFavorite(String token, String infoHash) async {
    final data = await _request('POST', 'favorites/$infoHash', token: token);
    return FavoriteState.fromJson(_map(data));
  }

  Future<FavoriteState> removeFavorite(String token, String infoHash) async {
    final data = await _request('DELETE', 'favorites/$infoHash', token: token);
    return FavoriteState.fromJson(_map(data));
  }

  // ---------------------------------------------------------------- history
  Future<HistoryPage> getHistory(String token, {String? action, int page = 1, int pageSize = 30}) async {
    final data = await _request('GET', 'history', token: token, query: {
      'action': action,
      'page': page,
      'page_size': pageSize,
    });
    return HistoryPage.fromJson(_map(data));
  }

  Future<void> clearHistory(String token) async {
    await _request('DELETE', 'history', token: token);
  }

  // ----------------------------------------------------------------- stream
  Future<StreamStatusModel> streamStatus(String infoHash, int fileIndex) async {
    final data = await _request('GET', 'stream/$infoHash/$fileIndex/status');
    return StreamStatusModel.fromJson(_map(data));
  }

  Future<StreamStatusModel> prepareStream(
    String infoHash,
    int fileIndex, {
    int offset = 0,
    Duration timeout = const Duration(seconds: 75),
  }) async {
    final data = await _request(
      'POST',
      'stream/$infoHash/$fileIndex/prepare',
      query: {'offset': offset},
      timeout: timeout,
    );
    return StreamStatusModel.fromJson(_map(data));
  }
}
