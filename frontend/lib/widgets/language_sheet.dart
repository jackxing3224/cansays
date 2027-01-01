import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/app_state.dart';
import '../core/theme.dart';
import '../l10n/app_localizations.dart';
import '../l10n/translations.dart';

Future<void> showLanguageSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => const _LanguageSheet(),
  );
}

class _LanguageSheet extends StatelessWidget {
  const _LanguageSheet();

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final state = context.watch<AppState>();
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.82),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: p.primarySoft,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(Icons.language_rounded, color: p.primary, size: 20),
                      ),
                      const SizedBox(width: 12),
                      Text(context.tr('language_title'), style: Theme.of(context).textTheme.titleLarge),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(
                        children: [
                          for (final code in kLocaleCodes)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: _LanguageTile(
                                code: code,
                                selected: state.localeCode == code,
                                onTap: () async {
                                  await context.read<AppState>().setLocale(code);
                                  if (context.mounted) Navigator.of(context).pop();
                                },
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LanguageTile extends StatelessWidget {
  const _LanguageTile({required this.code, required this.selected, required this.onTap});
  final String code;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Material(
      color: selected ? p.primarySoft : p.surfaceAlt.withValues(alpha: p.isDark ? 1 : 0.6),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: selected ? p.primary.withValues(alpha: 0.45) : p.border),
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: selected ? p.primary : p.surface,
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(color: selected ? Colors.transparent : p.border),
                ),
                child: Text(
                  code == 'zh-CN' ? '简' : (code == 'zh-TW' ? '繁' : code.split('-').first.toUpperCase()),
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: selected ? Colors.white : p.inkSoft,
                    letterSpacing: 0.2,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  kLocaleNativeNames[code] ?? code,
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                    color: selected ? p.primary : p.ink,
                  ),
                ),
              ),
              if (selected) Icon(Icons.check_circle_rounded, color: p.primary, size: 22),
            ],
          ),
        ),
      ),
    );
  }
}
