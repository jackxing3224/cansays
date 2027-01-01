import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../core/theme.dart';
import '../l10n/app_localizations.dart';
import 'ui.dart';

/// Sign-in call to action shown on pages that require an account.
class AuthPrompt extends StatelessWidget {
  const AuthPrompt({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.nextPath,
    this.accent = const Color(0xFF6366F1),
    this.compact = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String nextPath;
  final Color accent;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.symmetric(horizontal: 20, vertical: compact ? 20 : 48),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: SurfaceCard(
            padding: EdgeInsets.all(compact ? 24 : 32),
            radius: 26,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 84,
                  height: 84,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [accent.withValues(alpha: 0.24), accent.withValues(alpha: 0.06)],
                    ),
                    border: Border.all(color: accent.withValues(alpha: 0.24)),
                  ),
                  child: Icon(icon, size: 36, color: accent),
                ),
                const SizedBox(height: 22),
                Text(title, textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height: 10),
                Text(subtitle, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyMedium),
                const SizedBox(height: 26),
                GradientButton(
                  label: context.tr('sign_in'),
                  icon: Icons.login_rounded,
                  onPressed: () => context.push('/login?next=${Uri.encodeComponent(nextPath)}'),
                ),
                const SizedBox(height: 10),
                TextButton(
                  onPressed: () => context.push('/register?next=${Uri.encodeComponent(nextPath)}'),
                  child: Text(context.tr('create_account')),
                ),
                const SizedBox(height: 4),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.verified_user_outlined, size: 14, color: p.inkFaint),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        context.tr('auth_secure'),
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12, color: p.inkFaint),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
