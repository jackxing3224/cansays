import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../core/app_state.dart';
import '../core/error_text.dart';
import '../core/models.dart';
import '../core/theme.dart';
import '../l10n/app_localizations.dart';
import '../widgets/auth_prompt.dart';
import '../widgets/torrent_card.dart';
import '../widgets/ui.dart';

class FavoritesPage extends StatefulWidget {
  const FavoritesPage({super.key});

  @override
  State<FavoritesPage> createState() => _FavoritesPageState();
}

class _FavoritesPageState extends State<FavoritesPage> {
  static const int _pageSize = 18;

  final List<TorrentModel> _items = [];
  int _total = 0;
  int _page = 1;
  bool _hasMore = false;
  bool _loading = false;
  bool _loadingMore = false;
  String? _error;
  String? _loadedKey;

  Future<void> _loadFirst() async {
    final state = context.read<AppState>();
    final token = state.token;
    if (token == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await state.api.getFavorites(token, page: 1, pageSize: _pageSize);
      if (!mounted || state.token != token) return;
      setState(() {
        _items
          ..clear()
          ..addAll(result.items.map((e) => e.torrent));
        _total = result.total;
        _page = 1;
        _hasMore = result.items.length < result.total;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || state.token != token) return;
      setState(() {
        _loading = false;
        _error = localizedError(context, e);
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore) return;
    final state = context.read<AppState>();
    final token = state.token;
    if (token == null) return;
    setState(() => _loadingMore = true);
    try {
      final result = await state.api.getFavorites(token, page: _page + 1, pageSize: _pageSize);
      if (!mounted || state.token != token) return;
      final existing = _items.map((e) => e.infoHash).toSet();
      setState(() {
        _items.addAll(result.items.map((e) => e.torrent).where((e) => existing.add(e.infoHash)));
        _total = result.total;
        _page += 1;
        _hasMore = _items.length < _total;
        _loadingMore = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadingMore = false);
      final messenger = ScaffoldMessenger.of(context);
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(SnackBar(content: Text(localizedError(context, e))));
    }
  }

  void _ensureKey(AppState state) {
    final key = '${state.token ?? ''}|${state.favoritesRevision}|${state.isLoggedIn}';
    if (key == _loadedKey) return;
    _loadedKey = key;
    _items.clear();
    _total = 0;
    _page = 1;
    _hasMore = false;
    _error = null;
    _loading = state.isLoggedIn;
    if (state.isLoggedIn) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadFirst();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    _ensureKey(state);
    if (!state.isLoggedIn) {
      return AuthPrompt(
        icon: Icons.favorite_rounded,
        title: context.tr('favorites_login_title'),
        subtitle: context.tr('favorites_login_sub'),
        nextPath: '/favorites',
        accent: const Color(0xFFE5487C),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final wide = width >= 980;
        final pad = wide ? 28.0 : 16.0;
        final contentWidth = (width > 1280 ? 1280.0 : width) - pad * 2;
        return SingleChildScrollView(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1280),
              child: Padding(
                padding: EdgeInsets.fromLTRB(pad, wide ? 28 : 16, pad, 40),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(context.tr('favorites_title'), style: Theme.of(context).textTheme.headlineLarge?.copyWith(fontSize: wide ? 34 : 28)),
                              const SizedBox(height: 6),
                              Text(context.tr('favorites_sub'), style: Theme.of(context).textTheme.bodyMedium),
                            ],
                          ),
                        ),
                        if (!_loading && _error == null)
                          InfoPill(
                            icon: Icons.bookmark_rounded,
                            label: context.tr('favorites_count', {'count': _total}),
                            color: const Color(0xFFE5487C),
                          ),
                        const SizedBox(width: 8),
                        SoftIconButton(
                          icon: Icons.refresh_rounded,
                          tooltip: context.tr('action_retry'),
                          onTap: _loadFirst,
                        ),
                      ],
                    ),
                    const SizedBox(height: 22),
                    _buildContent(contentWidth),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildContent(double width) {
    final p = context.palette;
    if (_loading) {
      return _FavoritesGrid(
        width: width,
        children: List.generate(6, (_) => const TorrentCardSkeleton()),
      );
    }
    if (_error != null && _items.isEmpty) {
      return ErrorView(message: _error!, onRetry: _loadFirst);
    }
    if (_items.isEmpty) {
      return EmptyState(
        icon: Icons.favorite_border_rounded,
        title: context.tr('favorites_empty_title'),
        subtitle: context.tr('favorites_empty_sub'),
        actionLabel: context.tr('favorites_explore'),
        onAction: () => context.go('/'),
        accent: const Color(0xFFE5487C),
      );
    }
    return Column(
      children: [
        _FavoritesGrid(
          width: width,
          children: [
            for (final torrent in _items)
              TorrentCard(
                torrent: torrent,
                onTap: () => context.push('/torrent/${torrent.infoHash}'),
                onPlay: torrent.canStream
                    ? () => context.push('/watch/${torrent.infoHash}?file=${torrent.primaryFileIndex ?? 0}')
                    : null,
              ),
          ],
        ),
        const SizedBox(height: 24),
        if (_hasMore)
          OutlinedButton.icon(
            onPressed: _loadingMore ? null : _loadMore,
            icon: _loadingMore
                ? SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: p.primary))
                : const Icon(Icons.expand_more_rounded, size: 20),
            label: Text(context.tr('load_more')),
            style: OutlinedButton.styleFrom(backgroundColor: p.surface, padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 15)),
          ),
      ],
    );
  }
}

class _FavoritesGrid extends StatelessWidget {
  const _FavoritesGrid({required this.width, required this.children});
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
