import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../core/app_state.dart';
import '../core/theme.dart';
import '../l10n/app_localizations.dart';
import 'brand_logo.dart';
import 'language_sheet.dart';

class LanguageActionButton extends StatelessWidget {
  const LanguageActionButton({super.key, this.compact = false, this.onSurface = false});
  final bool compact;
  final bool onSurface;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final state = context.watch<AppState>();
    final label = compact ? state.localeCode.split('-').first.toUpperCase() : nativeLanguageName(state.localeCode);
    final background = onSurface ? Colors.white.withValues(alpha: 0.12) : p.surface;
    final border = onSurface ? Colors.white.withValues(alpha: 0.2) : p.border;
    final foreground = onSurface ? Colors.white : p.ink;
    final iconColor = onSurface ? Colors.white.withValues(alpha: 0.85) : p.inkSoft;
    return Tooltip(
      message: context.tr('language_title'),
      child: Material(
        color: background,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(13),
          side: BorderSide(color: border),
        ),
        child: InkWell(
          onTap: () => showLanguageSheet(context),
          borderRadius: BorderRadius.circular(13),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: compact ? 10 : 13, vertical: 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.language_rounded, size: 18, color: iconColor),
                const SizedBox(width: 6),
                Text(label, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: foreground)),
                if (!compact) ...[
                  const SizedBox(width: 3),
                  Icon(Icons.keyboard_arrow_down_rounded, size: 17, color: onSurface ? Colors.white70 : p.inkFaint),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class ThemeActionButton extends StatelessWidget {
  const ThemeActionButton({super.key, this.onSurface = false});
  final bool onSurface;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final state = context.watch<AppState>();
    final icon = switch (state.themeMode) {
      ThemeMode.light => Icons.light_mode_rounded,
      ThemeMode.dark => Icons.dark_mode_rounded,
      ThemeMode.system => Icons.brightness_auto_rounded,
    };
    return Tooltip(
      message: context.tr('theme_title'),
      child: Material(
        color: onSurface ? Colors.white.withValues(alpha: 0.12) : p.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(13),
          side: BorderSide(color: onSurface ? Colors.white.withValues(alpha: 0.2) : p.border),
        ),
        child: InkWell(
          onTap: () {
            final next = switch (state.themeMode) {
              ThemeMode.system => ThemeMode.light,
              ThemeMode.light => ThemeMode.dark,
              ThemeMode.dark => ThemeMode.system,
            };
            state.setThemeMode(next);
          },
          borderRadius: BorderRadius.circular(13),
          child: SizedBox(
            width: 42,
            height: 42,
            child: Icon(icon, size: 19, color: onSurface ? Colors.white : p.inkSoft),
          ),
        ),
      ),
    );
  }
}

class AuthActionButton extends StatelessWidget {
  const AuthActionButton({super.key, this.compact = false});
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final state = context.watch<AppState>();
    if (state.isLoggedIn) {
      final user = state.user!;
      return Material(
        color: p.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(999),
          side: BorderSide(color: p.border),
        ),
        child: InkWell(
          onTap: () => context.go('/profile'),
          borderRadius: BorderRadius.circular(999),
          child: Padding(
            padding: EdgeInsets.fromLTRB(5, 4, compact ? 5 : 14, 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 36,
                  height: 36,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(gradient: kBrandGradientSoft, shape: BoxShape.circle),
                  child: Text(
                    user.initial,
                    style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w800),
                  ),
                ),
                if (!compact) ...[
                  const SizedBox(width: 9),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 120),
                    child: Text(
                      user.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: p.ink),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }
    if (compact) {
      return Tooltip(
        message: context.tr('sign_in'),
        child: Material(
          color: p.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(13),
            side: BorderSide(color: p.border),
          ),
          child: InkWell(
            onTap: () => context.push('/login'),
            borderRadius: BorderRadius.circular(13),
            child: SizedBox(
              width: 42,
              height: 42,
              child: Icon(Icons.login_rounded, size: 19, color: p.primary),
            ),
          ),
        ),
      );
    }
    return FilledButton(
      onPressed: () => context.push('/login'),
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 42),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
      ),
      child: Text(context.tr('sign_in')),
    );
  }
}

/// Bar used by full-screen secondary pages (detail, history) with a back button.
class SecondaryTopBar extends StatelessWidget {
  const SecondaryTopBar({super.key, required this.onBack, this.title, this.backTooltip});
  final VoidCallback onBack;
  final String? title;
  final String? backTooltip;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= 980;
    return Container(
      decoration: BoxDecoration(
        color: p.bg.withValues(alpha: 0.92),
        border: Border(bottom: BorderSide(color: p.border.withValues(alpha: 0.8))),
      ),
      child: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1240),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: wide ? 28 : 14, vertical: 10),
              child: Row(
                children: [
                  Tooltip(
                    message: backTooltip ?? context.tr('action_back'),
                    child: Material(
                      color: p.surface,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(13),
                        side: BorderSide(color: p.border),
                      ),
                      child: InkWell(
                        onTap: onBack,
                        borderRadius: BorderRadius.circular(13),
                        child: const SizedBox(
                          width: 42,
                          height: 42,
                          child: Icon(Icons.arrow_back_rounded, size: 20),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  if (wide)
                    BrandLogo(size: 30, onTap: () => context.go('/'))
                  else
                    BrandLogo(size: 30, showWordmark: false, onTap: () => context.go('/')),
                  if (title != null) ...[
                    const SizedBox(width: 14),
                    Container(width: 1, height: 22, color: p.border),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        title!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: p.ink),
                      ),
                    ),
                  ] else
                    const Spacer(),
                  const SizedBox(width: 10),
                  const LanguageActionButton(compact: true),
                  const SizedBox(width: 8),
                  const ThemeActionButton(),
                  const SizedBox(width: 8),
                  AuthActionButton(compact: !wide),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
