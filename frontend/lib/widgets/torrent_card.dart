import 'package:flutter/material.dart';

import '../core/formatters.dart';
import '../core/models.dart';
import '../core/theme.dart';
import '../l10n/app_localizations.dart';
import 'torrent_actions.dart';
import 'ui.dart';

class TorrentCard extends StatefulWidget {
  const TorrentCard({
    super.key,
    required this.torrent,
    required this.onTap,
    this.onPlay,
  });

  final TorrentModel torrent;
  final VoidCallback onTap;
  final VoidCallback? onPlay;

  @override
  State<TorrentCard> createState() => _TorrentCardState();
}

class _TorrentCardState extends State<TorrentCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = widget.torrent;
    final color = categoryColor(t.category);
    final showPlay = t.canStream && widget.onPlay != null;
    final radius = BorderRadius.circular(22);

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      cursor: SystemMouseCursors.click,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOut,
        transform: Matrix4.translationValues(0, _hovered ? -2 : 0, 0),
        decoration: BoxDecoration(
          color: p.surface,
          borderRadius: radius,
          border: Border.all(color: _hovered ? p.primary.withValues(alpha: 0.45) : p.border, width: _hovered ? 1.3 : 1),
          boxShadow: [
            BoxShadow(
              color: p.shadow,
              blurRadius: _hovered ? 34 : 22,
              offset: Offset(0, _hovered ? 16 : 10),
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: widget.onTap,
            borderRadius: radius,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 14, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: p.isDark ? 0.22 : 0.12),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Icon(categoryIcon(t.category), color: color, size: 22),
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    categoryLabel(context, t.category),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w800,
                                      color: p.isDark ? Color.lerp(color, Colors.white, 0.35) : Color.lerp(color, Colors.black, 0.2),
                                      letterSpacing: 0.1,
                                    ),
                                  ),
                                ),
                                if (t.extension.isNotEmpty) ...[
                                  const SizedBox(width: 6),
                                  Text(
                                    t.extension.toUpperCase(),
                                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: p.inkFaint, letterSpacing: 0.5),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 4),
                            Row(
                              children: [
                                Text(
                                  timeAgo(context, t.discoveredAt),
                                  style: TextStyle(fontSize: 12.5, color: p.inkFaint, fontWeight: FontWeight.w500),
                                ),
                                if (t.isDemo) ...[const SizedBox(width: 8), const DemoBadge()],
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        formatBytes(t.sizeBytes),
                        style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: p.ink, letterSpacing: -0.2),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Tooltip(
                    message: t.name,
                    waitDuration: const Duration(milliseconds: 600),
                    child: Text(
                      t.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16.5,
                        height: 1.32,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.25,
                        color: p.ink,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Icon(Icons.folder_copy_outlined, size: 15, color: p.inkFaint),
                      const SizedBox(width: 5),
                      Text(
                        context.tr(t.fileCount == 1 ? 'card_files_one' : 'card_files', {'count': t.fileCount}),
                        style: TextStyle(fontSize: 13, color: p.inkSoft, fontWeight: FontWeight.w500),
                      ),
                      const SizedBox(width: 12),
                      Icon(Icons.play_circle_outline_rounded, size: 15, color: p.inkFaint),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          formatCount(t.viewCount),
                          style: TextStyle(fontSize: 13, color: p.inkSoft, fontWeight: FontWeight.w500),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      if (showPlay)
                        _PlayPill(
                          label: context.tr('card_play'),
                          onTap: widget.onPlay!,
                        )
                      else
                        SizedBox(
                          height: 36,
                          child: Row(
                            children: [
                              Icon(Icons.bolt_rounded, size: 16, color: p.warning),
                              const SizedBox(width: 3),
                              Text(
                                formatCount(t.seeders),
                                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: p.inkSoft),
                              ),
                            ],
                          ),
                        ),
                      const Spacer(),
                      Tooltip(
                        message: context.tr('card_copy_magnet'),
                        child: _MiniIconButton(
                          icon: Icons.link_rounded,
                          onTap: () => copyMagnetLink(context, t),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Tooltip(
                        message: context.tr('card_open'),
                        child: _MiniIconButton(
                          icon: Icons.arrow_forward_rounded,
                          onTap: widget.onTap,
                          highlighted: _hovered,
                        ),
                      ),
                    ],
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

class _PlayPill extends StatelessWidget {
  const _PlayPill({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(12);
    return Material(
      color: Colors.transparent,
      child: Ink(
        decoration: BoxDecoration(
          gradient: kBrandGradientSoft,
          borderRadius: radius,
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF4F46E5).withValues(alpha: 0.25),
              blurRadius: 14,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: radius,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.play_arrow_rounded, size: 18, color: Colors.white),
                const SizedBox(width: 4),
                Text(label, style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w800)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MiniIconButton extends StatelessWidget {
  const _MiniIconButton({required this.icon, required this.onTap, this.highlighted = false});
  final IconData icon;
  final VoidCallback onTap;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Material(
      color: highlighted ? p.primary : p.surfaceAlt,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(11),
        side: BorderSide(color: highlighted ? Colors.transparent : p.border),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(11),
        child: SizedBox(
          width: 36,
          height: 36,
          child: Icon(icon, size: 18, color: highlighted ? Colors.white : p.inkSoft),
        ),
      ),
    );
  }
}

/// Skeleton placeholder matching TorrentCard's layout.
class TorrentCardSkeleton extends StatelessWidget {
  const TorrentCardSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const SkeletonBox(width: 44, height: 44, radius: 14),
              const SizedBox(width: 11),
              const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SkeletonBox(width: 70, height: 12),
                  SizedBox(height: 8),
                  SkeletonBox(width: 104, height: 10),
                ],
              ),
              const Spacer(),
              const SkeletonBox(width: 56, height: 16),
            ],
          ),
          const SizedBox(height: 16),
          const SkeletonBox(height: 18, width: 320),
          const SizedBox(height: 8),
          const SkeletonBox(height: 18, width: 210),
          const SizedBox(height: 14),
          Row(
            children: [
              const SkeletonBox(width: 80, height: 12),
              const Spacer(),
              const SkeletonBox(width: 36, height: 36, radius: 11),
              const SizedBox(width: 8),
              const SkeletonBox(width: 36, height: 36, radius: 11),
            ],
          ),
        ],
      ),
    );
  }
}
