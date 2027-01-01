import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../l10n/app_localizations.dart';

const List<String> kCategoryOrder = [
  'video',
  'audio',
  'image',
  'software',
  'game',
  'document',
  'archive',
  'other',
];

Color categoryColor(String? category) {
  switch (category) {
    case 'video':
      return const Color(0xFF6366F1);
    case 'audio':
      return const Color(0xFFEC4899);
    case 'image':
      return const Color(0xFFF59E0B);
    case 'software':
      return const Color(0xFF0EA5E9);
    case 'game':
      return const Color(0xFF8B5CF6);
    case 'document':
      return const Color(0xFF10B981);
    case 'archive':
      return const Color(0xFFF97316);
    default:
      return const Color(0xFF64748B);
  }
}

IconData categoryIcon(String? category) {
  switch (category) {
    case 'video':
      return Icons.movie_creation_rounded;
    case 'audio':
      return Icons.headphones_rounded;
    case 'image':
      return Icons.image_rounded;
    case 'software':
      return Icons.memory_rounded;
    case 'game':
      return Icons.sports_esports_rounded;
    case 'document':
      return Icons.auto_stories_rounded;
    case 'archive':
      return Icons.folder_zip_rounded;
    case 'all':
      return Icons.grid_view_rounded;
    default:
      return Icons.category_rounded;
  }
}

String categoryKey(String? category) {
  if (category == null || category.isEmpty) return 'cat_all';
  final key = 'cat_$category';
  return kCategoryOrder.contains(category) ? key : 'cat_other';
}

String categoryLabel(BuildContext context, String? category) => context.tr(categoryKey(category));

class CategoryBadge extends StatelessWidget {
  const CategoryBadge({super.key, required this.category, this.compact = false});

  final String category;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final color = categoryColor(category);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 10, vertical: compact ? 4 : 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: p.isDark ? 0.22 : 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(categoryIcon(category), size: compact ? 13 : 15, color: color),
          const SizedBox(width: 5),
          Text(
            categoryLabel(context, category),
            style: TextStyle(
              fontSize: compact ? 11.5 : 12.5,
              fontWeight: FontWeight.w700,
              color: p.isDark ? Color.lerp(color, Colors.white, 0.35) : Color.lerp(color, Colors.black, 0.18),
              height: 1.1,
            ),
          ),
        ],
      ),
    );
  }
}

class DemoBadge extends StatelessWidget {
  const DemoBadge({super.key});
  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: p.warning.withValues(alpha: p.isDark ? 0.2 : 0.14),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        context.tr('card_demo'),
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w800,
          color: p.isDark ? const Color(0xFFFCD34D) : const Color(0xFF9A6400),
          height: 1.1,
        ),
      ),
    );
  }
}

/// A softly elevated surface container used across the app.
class SurfaceCard extends StatelessWidget {
  const SurfaceCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.radius = 22,
    this.color,
    this.borderColor,
    this.onTap,
    this.showBorder = true,
    this.shadow = true,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Color? color;
  final Color? borderColor;
  final VoidCallback? onTap;
  final bool showBorder;
  final bool shadow;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final decoration = BoxDecoration(
      color: color ?? p.surface,
      borderRadius: BorderRadius.circular(radius),
      border: showBorder ? Border.all(color: borderColor ?? p.border) : null,
      boxShadow: shadow
          ? [BoxShadow(color: p.shadow, blurRadius: 28, offset: const Offset(0, 12))]
          : null,
    );
    if (onTap == null) {
      return Container(decoration: decoration, padding: padding, child: child);
    }
    return Material(
      color: Colors.transparent,
      child: Ink(
        decoration: decoration,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(radius),
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

class GradientButton extends StatelessWidget {
  const GradientButton({
    super.key,
    required this.label,
    this.onPressed,
    this.icon,
    this.loading = false,
    this.expand = true,
    this.height = 54,
    this.gradient = kBrandGradient,
    this.trailing,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool loading;
  final bool expand;
  final double height;
  final Gradient gradient;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !loading;
    final radius = BorderRadius.circular(16);
    final content = Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (loading)
          const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white),
          )
        else if (icon != null)
          Icon(icon, size: 20, color: Colors.white),
        if (loading || icon != null) const SizedBox(width: 9),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: Colors.white, letterSpacing: 0.1),
          ),
        ),
        if (trailing != null) ...[const SizedBox(width: 8), trailing!],
      ],
    );

    return Opacity(
      opacity: enabled ? 1 : 0.55,
      child: Container(
        height: height,
        constraints: BoxConstraints(minWidth: expand ? 0 : 64),
        decoration: BoxDecoration(
          borderRadius: radius,
          gradient: gradient,
          boxShadow: enabled
              ? [
                  BoxShadow(
                    color: const Color(0xFF4F46E5).withValues(alpha: context.palette.isDark ? 0.2 : 0.28),
                    blurRadius: 22,
                    offset: const Offset(0, 10),
                  ),
                ]
              : null,
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: enabled ? onPressed : null,
            borderRadius: radius,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 22),
              child: content,
            ),
          ),
        ),
      ),
    );
  }
}

class SkeletonBox extends StatefulWidget {
  const SkeletonBox({super.key, this.width, this.height = 16, this.radius = 10});
  final double? width;
  final double height;
  final double radius;

  @override
  State<SkeletonBox> createState() => _SkeletonBoxState();
}

class _SkeletonBoxState extends State<SkeletonBox> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) => Container(
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(
          color: p.surfaceAlt.withValues(alpha: 0.55 + 0.4 * _controller.value),
          borderRadius: BorderRadius.circular(widget.radius),
        ),
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.actionLabel,
    this.onAction,
    this.accent = const Color(0xFF6366F1),
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 36),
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
                    colors: [accent.withValues(alpha: 0.22), accent.withValues(alpha: 0.06)],
                  ),
                  border: Border.all(color: accent.withValues(alpha: 0.22)),
                ),
                child: Icon(icon, size: 36, color: accent),
              ),
              const SizedBox(height: 22),
              Text(title, textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 10),
              Text(subtitle, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyMedium),
              if (actionLabel != null && onAction != null) ...[
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed: onAction,
                  icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                  label: Text(actionLabel!),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class ErrorView extends StatelessWidget {
  const ErrorView({super.key, required this.message, required this.onRetry, this.compact = false});

  final String message;
  final VoidCallback onRetry;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Center(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 24, vertical: compact ? 24 : 48),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: p.danger.withValues(alpha: 0.12),
              ),
              child: Icon(Icons.wifi_tethering_error_rounded, size: 32, color: p.danger),
            ),
            const SizedBox(height: 18),
            Text(
              message,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 18),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: Text(context.tr('action_retry')),
            ),
          ],
        ),
      ),
    );
  }
}

/// Centered content column with consistent horizontal padding and max width.
class PageWidth extends StatelessWidget {
  const PageWidth({super.key, required this.child, this.maxWidth = 1240, this.padding});
  final Widget child;
  final double maxWidth;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: Padding(
          padding: padding ?? const EdgeInsets.symmetric(horizontal: 20),
          child: child,
        ),
      ),
    );
  }
}

/// A rounded icon button with a soft background, used for app bar actions.
class SoftIconButton extends StatelessWidget {
  const SoftIconButton({
    super.key,
    required this.icon,
    this.onTap,
    this.tooltip,
    this.size = 42,
    this.iconSize = 20,
    this.filled = false,
    this.foreground,
  });

  final IconData icon;
  final VoidCallback? onTap;
  final String? tooltip;
  final double size;
  final double iconSize;
  final bool filled;
  final Color? foreground;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final button = Material(
      color: filled ? p.primary : p.surfaceAlt,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: filled ? BorderSide.none : BorderSide(color: p.border),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: SizedBox(
          width: size,
          height: size,
          child: Icon(icon, size: iconSize, color: foreground ?? (filled ? Colors.white : p.inkSoft)),
        ),
      ),
    );
    if (tooltip == null) return button;
    return Tooltip(message: tooltip!, child: button);
  }
}

/// Small status/label chip.
class InfoPill extends StatelessWidget {
  const InfoPill({super.key, required this.icon, required this.label, this.color, this.dense = false});
  final IconData icon;
  final String label;
  final Color? color;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final c = color ?? p.inkSoft;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: dense ? 9 : 12, vertical: dense ? 5 : 7),
      decoration: BoxDecoration(
        color: p.isDark ? p.surfaceAlt : p.surface,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: p.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: dense ? 13 : 15, color: c),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(fontSize: dense ? 12 : 13, fontWeight: FontWeight.w600, color: p.inkSoft, height: 1.1),
          ),
        ],
      ),
    );
  }
}
