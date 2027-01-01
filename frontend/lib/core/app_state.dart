import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/app_localizations.dart' as l10n;
import 'api_client.dart';
import 'api_config.dart';
import 'models.dart';

/// Resolve a backend/system locale to one of Cansays' supported UI language codes.
String supportedLocaleCode(String? code) {
  final raw = (code ?? '').replaceAll('_', '-');
  const supported = ['en', 'zh-CN', 'zh-TW', 'ja', 'ko', 'fr', 'de', 'es', 'hi'];
  if (supported.contains(raw)) return raw;
  final lower = raw.toLowerCase();
  if (lower.startsWith('zh')) {
    if (lower.contains('tw') || lower.contains('hk') || lower.contains('mo') || lower.contains('hant')) {
      return 'zh-TW';
    }
    return 'zh-CN';
  }
  final prefix = lower.split('-').first;
  return supported.contains(prefix) ? prefix : 'en';
}

class AppState extends ChangeNotifier {
  AppState({ApiClient? api}) : api = api ?? ApiClient();

  final ApiClient api;

  String? _token;
  UserModel? _user;
  String _localeCode = 'en';
  ThemeMode _themeMode = ThemeMode.system;
  bool _initialized = false;
  int _favoritesRevision = 0;
  int _historyRevision = 0;
  int _profileRevision = 0;
  Future<SharedPreferences>? _prefsFuture;

  String? get token => _token;
  UserModel? get user => _user;
  bool get isLoggedIn => _token != null && _user != null;
  bool get initialized => _initialized;
  String get localeCode => _localeCode;
  Locale get locale => l10n.localeFromCode(_localeCode);
  ThemeMode get themeMode => _themeMode;
  int get favoritesRevision => _favoritesRevision;
  int get historyRevision => _historyRevision;
  int get profileRevision => _profileRevision;
  String get apiBaseUrl => ApiConfig.baseUrl;

  Future<SharedPreferences> get _prefs => _prefsFuture ??= SharedPreferences.getInstance();

  static const _kToken = 'cansays_token';
  static const _kUser = 'cansays_user';
  static const _kLocale = 'cansays_locale';
  static const _kTheme = 'cansays_theme';

  Future<void> init() async {
    final prefs = await _prefs;
    final savedLocale = prefs.getString(_kLocale);
    if (savedLocale != null && savedLocale.isNotEmpty) {
      _localeCode = supportedLocaleCode(savedLocale);
    } else {
      final platform = WidgetsBinding.instance.platformDispatcher.locale;
      _localeCode = supportedLocaleCode(
        [platform.languageCode, if (platform.countryCode != null) platform.countryCode].join('-'),
      );
    }
    switch (prefs.getString(_kTheme)) {
      case 'light':
        _themeMode = ThemeMode.light;
      case 'dark':
        _themeMode = ThemeMode.dark;
      default:
        _themeMode = ThemeMode.system;
    }
    _token = prefs.getString(_kToken);
    if (_token != null && _token!.isNotEmpty) {
      final cached = prefs.getString(_kUser);
      if (cached != null && cached.isNotEmpty) {
        try {
          _user = UserModel.fromJson(Map<String, dynamic>.from(jsonDecode(cached) as Map));
        } catch (_) {
          _user = null;
        }
      }
      await refreshSession(silent: true);
    }
    _initialized = true;
    notifyListeners();
  }

  Future<void> refreshSession({bool silent = false}) async {
    final currentToken = _token;
    if (currentToken == null) return;
    try {
      final result = await api.me(currentToken);
      _user = result.user;
      await _persistUser();
      if (!silent) notifyListeners();
    } on ApiException catch (e) {
      if (e.isUnauthorized) {
        await _clearAuth();
        if (!silent) notifyListeners();
      }
      // Network errors keep the cached session; the UI stays usable offline.
    }
  }

  Future<void> setLocale(String code) async {
    final normalized = supportedLocaleCode(code);
    if (normalized == _localeCode) return;
    _localeCode = normalized;
    final prefs = await _prefs;
    await prefs.setString(_kLocale, normalized);
    notifyListeners();
    if (_token != null) {
      try {
        _user = await api.updateProfile(_token!, locale: normalized);
        await _persistUser();
        _profileRevision++;
      } catch (_) {
        // Locale is already applied locally; server sync can retry next time.
      }
    }
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    if (mode == _themeMode) return;
    _themeMode = mode;
    final prefs = await _prefs;
    await prefs.setString(_kTheme, mode.name);
    notifyListeners();
  }

  Future<void> completeAuth(AuthResult result) async {
    _token = result.accessToken;
    _user = result.user;
    final prefs = await _prefs;
    await prefs.setString(_kToken, result.accessToken);
    await prefs.setString(_kUser, jsonEncode(result.user.toJson()));
    _favoritesRevision++;
    _historyRevision++;
    _profileRevision++;
    notifyListeners();
  }

  Future<void> updateUser(UserModel user) async {
    _user = user;
    await _persistUser();
    _profileRevision++;
    notifyListeners();
  }

  Future<void> signOut() async {
    final currentToken = _token;
    if (currentToken != null) {
      await api.logout(currentToken);
    }
    await _clearAuth();
    _favoritesRevision++;
    _historyRevision++;
    _profileRevision++;
    notifyListeners();
  }

  void markFavoritesChanged() {
    _favoritesRevision++;
    notifyListeners();
  }

  void markHistoryChanged() {
    _historyRevision++;
    notifyListeners();
  }

  void markProfileChanged() {
    _profileRevision++;
    notifyListeners();
  }

  Future<void> _clearAuth() async {
    _token = null;
    _user = null;
    final prefs = await _prefs;
    await prefs.remove(_kToken);
    await prefs.remove(_kUser);
  }

  Future<void> _persistUser() async {
    if (_user == null) return;
    final prefs = await _prefs;
    await prefs.setString(_kUser, jsonEncode(_user!.toJson()));
  }
}
