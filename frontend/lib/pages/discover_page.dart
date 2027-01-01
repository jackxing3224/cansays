import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../core/app_state.dart';
import '../core/error_text.dart';
import '../core/formatters.dart';
import '../core/models.dart';
import '../core/theme.dart';
import '../l10n/app_localizations.dart';
import '../widgets/torrent_card.dart';
import '../widgets/ui.dart';

const List<String> _sortValues = [
  'relevance',
  'newest',
  'oldest',
  'largest',
  'smallest',
  'popular',
  'name',
];

String sortTranslationKey(String sort) => 'sort_$sort';

class DiscoverPage extends StatefulWidget {
  const DiscoverPage({
    super.key,
    this.query = '',
    this.category,
    this.sort = 'relevance',
  });

  final String query;
  final String? category;
  final String sort;

  @override
  State<DiscoverPage> createState() => _DiscoverPageState();
}

class _DiscoverPageState extends State<DiscoverPage> {
  static const int _pageSize = 18;

  late final TextEditingController _searchController;
  late final FocusNode _searchFocus;

  final List<TorrentModel> _items = [];
  int _total = 0;
  int _page = 1;
  bool _hasMore = false;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;
  CatalogStats? _stats;

  String get _query => widget.query.trim();
  String? get _category => (widget.category == null || widget.category!.isEmpty) ? null : widget.category;
  bool get _hasFilters => _query.isNotEmpty || _category != null;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController(text: _query);
    _searchFocus = FocusNode();
    _loadFirstPage();
    _loadStats();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  Future<void> _loadStats() async {
    try {
      final stats = await context.read<AppState>().api.getStats();
      if (mounted) setState(() => _stats = stats);
    } catch (_) {
      // Hero stats are decorative; keep the page usable when stats fail.
    }
  }

  Future<void> _loadFirstPage() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await context.read<AppState>().api.listTorrents(
            q: _query.isEmpty ? null : _query,
            category: _category,
            sort: widget.sort,
            page: 1,
            pageSize: _pageSize,
          );
      if (!mounted) return;
      setState(() {
        _items
          ..clear()
          ..addAll(page.items);
        _total = page.total;
        _page = page.page;
        _hasMore = page.hasMore;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = localizedError(context, e);
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore) return;
    setState(() => _loadingMore = true);
    try {
      final page = await context.read<AppState>().api.listTorrents(
            q: _query.isEmpty ? null : _query,
            category: _category,
            sort: widget.sort,
            page: _page + 1,
            pageSize: _pageSize,
          );
      if (!mounted) return;
      final existing = _items.map((e) => e.infoHash).toSet();
      setState(() {
        _items.addAll(page.items.where((e) => existing.add(e.infoHash)));
        _total = page.total;
        _page = page.page;
        _hasMore = page.hasMore;
        _loadingMore = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadingMore = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(localizedError(context, e))),
      );
    }
  }

  String _defaultSortFor(String q) => q.trim().isEmpty ? 'newest' : 'relevance';

  void _navigate({String? q, String? category, String? sort, bool clearCategory = false}) {
    final nextQuery = (q ?? _query).trim();
    final nextCategory = clearCategory ? null : (category ?? _category);
    final nextSort = sort ?? widget.sort;
    final params = <String, String>{};
    if (nextQuery.isNotEmpty) params['q'] = nextQuery;
    if (nextCategory != null) params['category'] = nextCategory;
    if (nextSort != _defaultSortFor(nextQuery)) params['sort'] = nextSort;
    if (params.isEmpty) {
      context.go('/');
    } else {
      context.go(Uri(path: '/search', queryParameters: params).toString());
    }
  }

  void _submitSearch() {
    _searchFocus.unfocus();
    final q = _searchController.text.trim();
    // Keep a sensible sort when a query is cleared or introduced.
    final currentSort = widget.sort;
    var nextSort = currentSort;
    if (q.isEmpty && (currentSort == 'relevance')) nextSort = 'newest';
    if (q.isNotEmpty && currentSort == 'newest') nextSort = 'relevance';
    _navigate(q: q, sort: nextSort);
  }

  void _clearFilters() {
    _searchController.clear();
    context.go('/');
  }

  void _openDetail(TorrentModel torrent) => context.push('/torrent/${torrent.infoHash}');

  void _openPlayer(TorrentModel torrent) {
    final fileIndex = torrent.primaryFileIndex ?? 0;
    context.push('/watch/${torrent.infoHash}?file=$fileIndex');
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final wide = width >= 980;
        final horizontal = wide ? 28.0 : 16.0;
        final contentWidth = (width > 1280 ? 1280.0 : width) - horizontal * 2;
        return SingleChildScrollView(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1280),
              child: Padding(
                padding: EdgeInsets.fromLTRB(horizontal, wide ? 26 : 14, horizontal, 40),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _HeroSection(
                      compact: _hasFilters,
                      controller: _searchController,
                      focusNode: _searchFocus,
                      stats: _stats,
                      onSubmit: _submitSearch,
                    ),
                    const SizedBox(height: 22),
                    _CategoryStrip(
                      selected: _category,
                      counts: _stats?.categoryCounts ?? const {},
                      onSelected: (value) => _navigate(category: value, clearCategory: value == null),
                    ),
                    const SizedBox(height: 24),
                    _HeaderRow(
                      hasFilters: _hasFilters,
                      query: _query,
                      category: _category,
                      total: _total,
                      loading: _loading,
                      sort: widget.sort,
                      onSortChanged: (value) {
                        if (value != null && value != widget.sort) _navigate(sort: value);
                      },
                    ),
                    const SizedBox(height: 16),
                    _buildBody(contentWidth, wide),
                    const SizedBox(height: 34),
                    Center(
                      child: Text(
                        context.tr('footer_note'),
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(color: context.palette.inkFaint),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildBody(double width, bool wide) {
    final p = context.palette;
    if (_loading) {
      return _CardGrid(
        width: width,
        children: List.generate(6, (_) => const TorrentCardSkeleton()),
      );
    }
    if (_error != null && _items.isEmpty) {
      return ErrorView(message: _error!, onRetry: _loadFirstPage);
    }
    if (_items.isEmpty) {
      return EmptyState(
        icon: Icons.travel_explore_rounded,
        title: context.tr('empty_title'),
        subtitle: context.tr('empty_subtitle'),
        actionLabel: _hasFilters ? context.tr('empty_button') : null,
        onAction: _hasFilters ? _clearFilters : null,
      );
    }
    return Column(
      children: [
        _CardGrid(
          width: width,
          children: [
            for (final torrent in _items)
              TorrentCard(
                torrent: torrent,
                onTap: () => _openDetail(torrent),
                onPlay: torrent.canStream ? () => _openPlayer(torrent) : null,
              ),
          ],
        ),
        const SizedBox(height: 26),
        if (_hasMore)
          OutlinedButton.icon(
            onPressed: _loadingMore ? null : _loadMore,
            icon: _loadingMore
                ? SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2, color: p.primary),
                  )
                : const Icon(Icons.expand_more_rounded, size: 20),
            label: Text(context.tr('load_more')),
            style: OutlinedButton.styleFrom(
              backgroundColor: p.surface,
              padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 15),
            ),
          )
        else
          Text(context.tr('no_more'), style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}

class _CardGrid extends StatelessWidget {
  const _CardGrid({required this.width, required this.children});
  final double width;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    const spacing = 18.0;
    final columns = width >= 1040 ? 3 : (width >= 660 ? 2 : 1);
    final cardWidth = (width - spacing * (columns - 1)) / columns;
    return Wrap(
      spacing: spacing,
      runSpacing: spacing,
      children: [
        for (final child in children) SizedBox(width: cardWidth, child: child),
      ],
    );
  }
}

// ------------------------------------------------------------------ hero
class _HeroSection extends StatelessWidget {
  const _HeroSection({
    required this.compact,
    required this.controller,
    required this.focusNode,
    required this.stats,
    required this.onSubmit,
  });

  final bool compact;
  final TextEditingController controller;
  final FocusNode focusNode;
  final CatalogStats? stats;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final narrow = width < 600;
    final radius = BorderRadius.circular(narrow ? 24 : 30);
    return ClipRRect(
      borderRadius: radius,
      child: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF3730A3), Color(0xFF5B21B6), Color(0xFF0E7490)],
            stops: [0.0, 0.52, 1.0],
          ),
        ),
        child: Stack(
          children: [
            Positioned.fill(child: CustomPaint(painter: _HeroDecorPainter())),
            Padding(
              padding: EdgeInsets.fromLTRB(narrow ? 20 : 40, compact ? (narrow ? 22 : 28) : (narrow ? 26 : 40), narrow ? 20 : 40, compact ? (narrow ? 22 : 28) : (narrow ? 26 : 38)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.13),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: Colors.white.withValues(alpha: 0.2)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 7,
                              height: 7,
                              decoration: const BoxDecoration(color: Color(0xFF67E8F9), shape: BoxShape.circle),
                            ),
                            const SizedBox(width: 7),
                            Flexible(
                              child: Text(
                                context.tr('hero_eyebrow'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Color(0xFFE0F2FE),
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 1.0,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Spacer(),
                      if (!narrow && stats != null) _CrawlerChip(running: stats!.crawler.running),
                    ],
                  ),
                  if (!compact) ...[
                    SizedBox(height: narrow ? 20 : 24),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 780),
                      child: Text(
                        context.tr('app_tagline'),
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: narrow ? 34 : 52,
                          fontWeight: FontWeight.w800,
                          height: 1.08,
                          letterSpacing: narrow ? -1.1 : -1.8,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 640),
                      child: Text(
                        context.tr('hero_subtitle'),
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.82),
                          fontSize: narrow ? 14.5 : 16.5,
                          height: 1.55,
                          fontWeight: FontWeight.w400,
                        ),
                      ),
                    ),
                  ],
                  SizedBox(height: compact ? 0 : (narrow ? 22 : 28)),
                  _SearchBar(controller: controller, focusNode: focusNode, onSubmit: onSubmit, narrow: narrow),
                  if (!compact && stats != null) ...[
                    SizedBox(height: narrow ? 20 : 24),
                    _StatsRow(stats: stats!),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CrawlerChip extends StatelessWidget {
  const _CrawlerChip({required this.running});
  final bool running;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              color: running ? const Color(0xFF6EE7B7) : Colors.white.withValues(alpha: 0.45),
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 7),
          Text(
            context.tr(running ? 'crawler_online' : 'crawler_offline'),
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.86),
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _SearchBar extends StatelessWidget {
  const _SearchBar({
    required this.controller,
    required this.focusNode,
    required this.onSubmit,
    required this.narrow,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final VoidCallback onSubmit;
  final bool narrow;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(18);
    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.18),
            blurRadius: 30,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Row(
        children: [
          const SizedBox(width: 10),
          const Icon(Icons.search_rounded, color: Color(0xFF6B7390), size: 22),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: controller,
              focusNode: focusNode,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => onSubmit(),
              style: const TextStyle(color: Color(0xFF0E1433), fontSize: 15.5, fontWeight: FontWeight.w500),
              cursorColor: const Color(0xFF4F46E5),
              decoration: InputDecoration(
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 14),
                hintText: context.tr('search_hint'),
                hintStyle: const TextStyle(color: Color(0xFF8A93AD), fontSize: 15, fontWeight: FontWeight.w400),
              ),
            ),
          ),
          const SizedBox(width: 6),
          GradientButton(
            label: context.tr('search_button'),
            icon: narrow ? null : Icons.arrow_forward_rounded,
            onPressed: onSubmit,
            expand: false,
            height: 48,
            gradient: const LinearGradient(colors: [Color(0xFF4F46E5), Color(0xFF6D28D9)]),
          ),
        ],
      ),
    );
  }
}

class _StatsRow extends StatelessWidget {
  const _StatsRow({required this.stats});
  final CatalogStats stats;

  @override
  Widget build(BuildContext context) {
    final items = [
      (Icons.link_rounded, formatCount(stats.totalTorrents), context.tr('hero_stat_torrents')),
      (Icons.movie_creation_rounded, formatCount(stats.videoTorrents), context.tr('hero_stat_videos')),
      (Icons.storage_rounded, formatBytes(stats.totalSizeBytes), context.tr('hero_stat_size')),
    ];
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final item in items)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.11),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(item.$1, size: 17, color: const Color(0xFFA5F3FC)),
                const SizedBox(width: 8),
                Text(
                  item.$2,
                  style: const TextStyle(color: Colors.white, fontSize: 15.5, fontWeight: FontWeight.w800, height: 1.1),
                ),
                const SizedBox(width: 7),
                Text(
                  item.$3,
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.74), fontSize: 12.5, fontWeight: FontWeight.w500),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _HeroDecorPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..color = Colors.white.withValues(alpha: 0.12);
    final fill = Paint()..color = Colors.white.withValues(alpha: 0.055);
    canvas.drawCircle(Offset(w * 0.88, h * 0.18), h * 0.62, fill);
    canvas.drawCircle(Offset(w * 0.88, h * 0.18), h * 0.44, ring);
    canvas.drawCircle(Offset(w * 0.88, h * 0.18), h * 0.72, ring);
    canvas.drawCircle(Offset(w * 0.08, h * 1.05), h * 0.5, fill);
    final accent = Paint()..color = const Color(0xFF67E8F9).withValues(alpha: 0.7);
    canvas.drawCircle(Offset(w * 0.74, h * 0.24), 4, accent);
    canvas.drawCircle(Offset(w * 0.93, h * 0.66), 3, Paint()..color = const Color(0xFFFDE68A).withValues(alpha: 0.75));

    // Subtle dot grid on the right half.
    final dot = Paint()..color = Colors.white.withValues(alpha: 0.10);
    for (var x = w * 0.55; x < w - 8; x += 26) {
      for (var y = 22.0; y < h - 12; y += 26) {
        canvas.drawCircle(Offset(x, y), 1.1, dot);
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

// ------------------------------------------------------------ category strip
class _CategoryStrip extends StatelessWidget {
  const _CategoryStrip({required this.selected, required this.counts, required this.onSelected});
  final String? selected;
  final Map<String, int> counts;
  final ValueChanged<String?> onSelected;

  @override
  Widget build(BuildContext context) {
    final entries = <String?>[null, ...kCategoryOrder];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      child: Row(
        children: [
          for (final category in entries) ...[
            _CategoryChip(
              category: category,
              selected: selected == category,
              count: category == null ? null : counts[category] ?? 0,
              onTap: () => onSelected(category),
            ),
            const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }
}

class _CategoryChip extends StatelessWidget {
  const _CategoryChip({required this.category, required this.selected, required this.onTap, this.count});
  final String? category;
  final bool selected;
  final VoidCallback onTap;
  final int? count;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final base = category == null ? p.primary : categoryColor(category);
    return Material(
      color: selected ? const Color(0xFF4F46E5) : p.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(999),
        side: BorderSide(color: selected ? Colors.transparent : p.border),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(categoryIcon(category ?? 'all'), size: 17, color: selected ? Colors.white : base),
              const SizedBox(width: 7),
              Text(
                categoryLabel(context, category),
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  color: selected ? Colors.white : p.ink,
                ),
              ),
              if (count != null && count! > 0) ...[
                const SizedBox(width: 7),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: selected ? Colors.white.withValues(alpha: 0.2) : p.surfaceAlt,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    formatCount(count),
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: selected ? Colors.white : p.inkFaint,
                      height: 1.1,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- header row
class _HeaderRow extends StatelessWidget {
  const _HeaderRow({
    required this.hasFilters,
    required this.query,
    required this.category,
    required this.total,
    required this.loading,
    required this.sort,
    required this.onSortChanged,
  });

  final bool hasFilters;
  final String query;
  final String? category;
  final int total;
  final bool loading;
  final String sort;
  final ValueChanged<String?> onSortChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final headline = query.isNotEmpty
        ? context.tr('results_for', {'q': query})
        : (category != null ? categoryLabel(context, category) : context.tr('browse_title'));
    final subtitle = loading
        ? context.tr('action_loading')
        : (hasFilters
            ? context.tr(total == 1 ? 'results_count_one' : 'results_count', {'count': total})
            : context.tr('browse_subtitle'));
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                headline,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontSize: 24),
              ),
              const SizedBox(height: 5),
              Text(subtitle, style: Theme.of(context).textTheme.bodyMedium),
            ],
          ),
        ),
        const SizedBox(width: 12),
        PopupMenuButton<String>(
          tooltip: context.tr('sort_title'),
          onSelected: onSortChanged,
          offset: const Offset(0, 48),
          itemBuilder: (_) => [
            for (final value in _sortValues)
              PopupMenuItem<String>(
                value: value,
                child: Row(
                  children: [
                    Icon(
                      value == sort ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded,
                      size: 18,
                      color: value == sort ? p.primary : p.inkFaint,
                    ),
                    const SizedBox(width: 10),
                    Text(
                      context.tr(sortTranslationKey(value)),
                      style: TextStyle(
                        fontWeight: value == sort ? FontWeight.w800 : FontWeight.w600,
                        color: value == sort ? p.primary : p.ink,
                      ),
                    ),
                  ],
                ),
              ),
          ],
          child: Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 13),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(13),
              border: Border.all(color: p.border),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.swap_vert_rounded, size: 18, color: p.inkSoft),
                const SizedBox(width: 6),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 128),
                  child: Text(
                    context.tr(sortTranslationKey(sort)),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: p.ink),
                  ),
                ),
                const SizedBox(width: 3),
                Icon(Icons.expand_more_rounded, size: 18, color: p.inkFaint),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
