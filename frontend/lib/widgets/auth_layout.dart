import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../l10n/app_localizations.dart';
import 'brand_logo.dart';
import 'top_actions.dart';

class AuthLayout extends StatelessWidget {
  const AuthLayout({
    super.key,
    required this.title,
    required this.subtitle,
    required this.child,
    this.footer,
  });

  final String title;
  final String subtitle;
  final Widget child;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 960;
          if (!wide) {
            return SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 36),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 480),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            BrandLogo(size: 32, onTap: () => Navigator.of(context).maybePop()),
                            const Spacer(),
                            const LanguageActionButton(compact: true),
                            const SizedBox(width: 8),
                            const ThemeActionButton(),
                          ],
                        ),
                        const SizedBox(height: 30),
                        _Heading(title: title, subtitle: subtitle),
                        const SizedBox(height: 24),
                        child,
                        if (footer != null) ...[const SizedBox(height: 20), footer!],
                      ],
                    ),
                  ),
                ),
              ),
            );
          }
          return Row(
            children: [
              Expanded(flex: 5, child: _BrandPanel()),
              Expanded(
                flex: 6,
                child: SafeArea(
                  child: Stack(
                    children: [
                      Positioned(
                        top: 18,
                        right: 24,
                        child: Row(
                          children: const [
                            LanguageActionButton(),
                            SizedBox(width: 8),
                            ThemeActionButton(),
                          ],
                        ),
                      ),
                      Center(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(48, 72, 48, 40),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 440),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _Heading(title: title, subtitle: subtitle),
                                const SizedBox(height: 28),
                                child,
                                if (footer != null) ...[const SizedBox(height: 22), footer!],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading({required this.title, required this.subtitle});
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.headlineLarge?.copyWith(fontSize: 32)),
        const SizedBox(height: 10),
        Text(subtitle, style: Theme.of(context).textTheme.bodyLarge?.copyWith(color: context.palette.inkSoft, fontSize: 15)),
      ],
    );
  }
}

class _BrandPanel extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final benefits = [
      context.tr('auth_benefit_1'),
      context.tr('auth_benefit_2'),
      context.tr('auth_benefit_3'),
    ];
    return Container(
      height: double.infinity,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF312E81), Color(0xFF4C1D95), Color(0xFF0E7490)],
          stops: [0.0, 0.55, 1.0],
        ),
      ),
      child: Stack(
        children: [
          Positioned.fill(child: CustomPaint(painter: _PanelPainter())),
          Padding(
            padding: const EdgeInsets.fromLTRB(48, 44, 48, 44),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                BrandLogo(size: 38, light: true, onTap: () => Navigator.of(context).maybePop()),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
                  ),
                  child: Text(
                    context.tr('auth_panel_eyebrow'),
                    style: const TextStyle(color: Color(0xFFE0F2FE), fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: 1.2),
                  ),
                ),
                const SizedBox(height: 22),
                Text(
                  context.tr('app_tagline'),
                  style: const TextStyle(color: Colors.white, fontSize: 46, fontWeight: FontWeight.w800, height: 1.08, letterSpacing: -1.6),
                ),
                const SizedBox(height: 16),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 430),
                  child: Text(
                    context.tr('hero_subtitle'),
                    style: TextStyle(color: Colors.white.withValues(alpha: 0.8), fontSize: 15.5, height: 1.6),
                  ),
                ),
                const SizedBox(height: 32),
                for (final benefit in benefits)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 24,
                          height: 24,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.16),
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
                          ),
                          child: const Icon(Icons.check_rounded, size: 15, color: Color(0xFFA5F3FC)),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              benefit,
                              style: TextStyle(color: Colors.white.withValues(alpha: 0.92), fontSize: 14.5, fontWeight: FontWeight.w500, height: 1.4),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 22),
                Row(
                  children: [
                    Icon(Icons.verified_user_outlined, size: 16, color: Colors.white.withValues(alpha: 0.65)),
                    const SizedBox(width: 7),
                    Text(
                      context.tr('auth_secure'),
                      style: TextStyle(color: Colors.white.withValues(alpha: 0.66), fontSize: 12.5, fontWeight: FontWeight.w500),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PanelPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..color = Colors.white.withValues(alpha: 0.10);
    canvas.drawCircle(Offset(w * 0.92, h * 0.12), w * 0.46, ring);
    canvas.drawCircle(Offset(w * 0.92, h * 0.12), w * 0.34, ring);
    canvas.drawCircle(Offset(w * 0.92, h * 0.12), w * 0.58, ring);
    canvas.drawCircle(Offset(w * 0.1, h * 0.92), w * 0.38, Paint()..color = Colors.white.withValues(alpha: 0.045));
    final dot = Paint()..color = Colors.white.withValues(alpha: 0.12);
    for (var x = w * 0.62; x < w - 20; x += 24) {
      for (var y = h * 0.42; y < h * 0.72; y += 24) {
        canvas.drawCircle(Offset(x, y), 1.1, dot);
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class AuthField extends StatelessWidget {
  const AuthField({
    super.key,
    required this.controller,
    required this.label,
    required this.hint,
    required this.icon,
    this.focusNode,
    this.errorText,
    this.keyboardType,
    this.obscureText = false,
    this.suffixIcon,
    this.onSubmitted,
    this.onChanged,
    this.enabled = true,
    this.autofillHints,
    this.trailing,
    this.textInputAction,
    this.maxLength,
  });

  final TextEditingController controller;
  final String label;
  final String hint;
  final IconData icon;
  final FocusNode? focusNode;
  final String? errorText;
  final TextInputType? keyboardType;
  final bool obscureText;
  final Widget? suffixIcon;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<String>? onChanged;
  final bool enabled;
  final Iterable<String>? autofillHints;
  final Widget? trailing;
  final TextInputAction? textInputAction;
  final int? maxLength;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final field = TextField(
      controller: controller,
      focusNode: focusNode,
      enabled: enabled,
      keyboardType: keyboardType,
      obscureText: obscureText,
      onSubmitted: onSubmitted,
      onChanged: onChanged,
      autofillHints: autofillHints,
      textInputAction: textInputAction ?? (trailing == null ? TextInputAction.done : TextInputAction.next),
      maxLength: maxLength,
      style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w500, color: p.ink),
      decoration: InputDecoration(
        hintText: hint,
        errorText: errorText,
        counterText: '',
        prefixIcon: Padding(
          padding: const EdgeInsets.only(left: 4),
          child: Icon(icon, size: 20),
        ),
        suffixIcon: suffixIcon,
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(
            label,
            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: p.ink, letterSpacing: 0.1),
          ),
        ),
        if (trailing == null)
          field
        else
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: field),
              const SizedBox(width: 10),
              SizedBox(height: 54, child: trailing!),
            ],
          ),
      ],
    );
  }
}

class DevCodeBanner extends StatelessWidget {
  const DevCodeBanner({super.key, required this.code});
  final String code;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: p.warning.withValues(alpha: p.isDark ? 0.14 : 0.1),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.warning.withValues(alpha: 0.28)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.construction_rounded, size: 18, color: p.warning),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SelectableText(
                  context.tr('auth_dev_code', {'code': code}),
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: p.ink),
                ),
                const SizedBox(height: 3),
                Text(
                  context.tr('auth_dev_code_hint'),
                  style: TextStyle(fontSize: 12, height: 1.45, color: p.inkSoft),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class AuthFooterLink extends StatelessWidget {
  const AuthFooterLink({super.key, required this.prefix, required this.action, required this.onTap});
  final String prefix;
  final String action;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Flexible(child: Text(prefix, style: TextStyle(fontSize: 14, color: p.inkSoft))),
        TextButton(
          onPressed: onTap,
          style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4), minimumSize: const Size(0, 32)),
          child: Text(action),
        ),
      ],
    );
  }
}
