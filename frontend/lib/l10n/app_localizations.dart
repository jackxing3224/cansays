import 'package:flutter/widgets.dart';

import 'translations.dart';

Locale localeFromCode(String code) {
  switch (code) {
    case 'zh-CN':
      return const Locale('zh', 'CN');
    case 'zh-TW':
      return const Locale('zh', 'TW');
    case 'ja':
      return const Locale('ja');
    case 'ko':
      return const Locale('ko');
    case 'fr':
      return const Locale('fr');
    case 'de':
      return const Locale('de');
    case 'es':
      return const Locale('es');
    case 'hi':
      return const Locale('hi');
    default:
      return const Locale('en');
  }
}

String localeCodeFromLocale(Locale locale) {
  final language = locale.languageCode.toLowerCase();
  if (language == 'zh') {
    final country = (locale.countryCode ?? '').toUpperCase();
    if (country == 'TW' || country == 'HK' || country == 'MO') return 'zh-TW';
    if (locale.scriptCode == 'Hant') return 'zh-TW';
    return 'zh-CN';
  }
  return kLocaleCodes.contains(language) ? language : 'en';
}

String nativeLanguageName(String code) => kLocaleNativeNames[code] ?? 'English';

List<Locale> get supportedAppLocales => kLocaleCodes.map(localeFromCode).toList(growable: false);

class AppLocalizations {
  AppLocalizations(this.localeCode) : _strings = kTranslations[localeCode] ?? kTranslations['en']!;

  final String localeCode;
  final Map<String, String> _strings;

  static AppLocalizations of(BuildContext context) {
    final value = Localizations.of<AppLocalizations>(context, AppLocalizations);
    return value ?? AppLocalizations('en');
  }

  String t(String key, [Map<String, Object?>? params]) {
    var value = _strings[key] ?? kTranslations['en']![key] ?? key;
    if (params != null) {
      params.forEach((name, replacement) {
        value = value.replaceAll('{$name}', '${replacement ?? ''}');
      });
    }
    return value;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate = _AppLocalizationsDelegate();
}

class _AppLocalizationsDelegate extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) => const {'en', 'zh', 'ja', 'ko', 'fr', 'de', 'es', 'hi'}
      .contains(locale.languageCode.toLowerCase());

  @override
  Future<AppLocalizations> load(Locale locale) async =>
      AppLocalizations(localeCodeFromLocale(locale));

  @override
  bool shouldReload(covariant LocalizationsDelegate<AppLocalizations> old) => false;
}

extension L10nContext on BuildContext {
  AppLocalizations get l10n => AppLocalizations.of(this);

  String tr(String key, [Map<String, Object?>? params]) => l10n.t(key, params);
}
