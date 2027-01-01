import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../core/app_state.dart';
import '../core/error_text.dart';
import '../core/formatters.dart';
import '../core/models.dart';
import '../core/theme.dart';
import '../l10n/app_localizations.dart';
import '../widgets/auth_prompt.dart';
import '../widgets/top_actions.dart';
import '../widgets/ui.dart';

class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key});

  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  final List<HistoryItem> _items = [];
  int _total = 0;
  int _page = 1;
  bool _loading = false;
  bool _loadingMore = false;
  String? _error;
  String? _action;
  String? _loadedKey;

  static const List<String?> _filters = [null, 'play', 'download', 'magnet', 'view'];

  void _ensureKey(AppState state) {
    final key = '${state.token ?? ''}|${state.isLoggedIn}|${state.historyRevision}|${_action ?? 'all'}';
    if (key == _loadedKey) return;
    _loadedKey = key;
    _items.clear();
    _total = 0;
    _page = 1;
    _error = null;
    _loading = state.isLoggedIn;
    if (state.isLoggedIn) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadFirst();
      });
    }
  }

  Future<void> _loadFirst() async {
    final state = context.read<AppState>();
    final token = state.token;
    if (token == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await state.api.getHistory(token, action: _action, page: 1, pageSize: 30);
      if (!mounted || state.token != token) return;
      setState(() {
        _items
          ..clear()
          ..addAll(result.items);
        _total = result.total;
        _page = 1;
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
    if (_loadingMore || _items.length >= _total) return;
    final state = context.read<AppState>();
    final token = state.token;
    if (token == null) return;
    setState(() => _loadingMore = true);
    try {
      final result = await state.api.getHistory(token, action: _action, page: _page + 1, pageSize: 30);
      if (!mounted || state.token != token) return;
      setState(() {
        _items.addAll(result.items);
        _total = result.total;
        _page += 1;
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

  Future<void> _clearHistory() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(context.tr('history_clear_confirm')),
        content: Text(context.tr('history_clear_sub')),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: Text(context.tr('action_cancel'))),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: context.palette.danger,
              minimumSize: const Size(0, 44),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            child: Text(context.tr('history_clear')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final state = context.read<AppState>();
    final token = state.token;
    if (token == null) return;
    try {
      await state.api.clearHistory(token);
      if (!mounted) return;
      setState(() {
        _items.clear();
        _total = 0;
      });
      state.markHistoryChanged();
      final messenger = ScaffoldMessenger.of(context);
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(SnackBar(content: Text(context.tr('history_cleared'))));
    } catch (e) {
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(SnackBar(content: Text(localizedError(context, e))));
    }
  }

  void _goBack() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/profile');
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    _ensureKey(state);
    return Scaffold(
      body: Column(
        children: [
          SecondaryTopBar(onBack: _goBack, title: context.tr('history_title')),
          Expanded(
            child: state.isLoggedIn
                ? _buildContent()
                : AuthPrompt(
                    icon: Icons.history_rounded,
                    title: context.tr('history_login_title'),
                    subtitle: context.tr('history_login_sub'),
                    nextPath: '/history',
                    accent: const Color(0xFF10B981),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildContent() {
    final p = context.palette;
    final wide = MediaQuery.sizeOf(context).width >= 760;
    return SingleChildScrollView(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 980),
          child: Padding(
            padding: EdgeInsets.fromLTRB(wide ? 28 : 16, wide ? 24 : 16, wide ? 28 : 16, 44),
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
                          Text(context.tr('history_title'), style: Theme.of(context).textTheme.headlineLarge?.copyWith(fontSize: wide ? 32 : 26)),
                          const SizedBox(height: 5),
                          Text(context.tr('history_sub'), style: Theme.of(context).textTheme.bodyMedium),
                        ],
                      ),
                    ),
                    if (_items.isNotEmpty)
                      TextButton.icon(
                        onPressed: _clearHistory,
                        icon: Icon(Icons.delete_sweep_outlined, size: 18, color: p.danger),
                        label: Text(context.tr('history_clear'), style: TextStyle(color: p.danger)),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  clipBehavior: Clip.none,
                  child: Row(
                    children: [
                      for (final filter in _filters) ...[
                        _FilterChip(
                          label: filter == null ? context.tr('history_filter_all') : context.tr('history_action_$filter'),
                          selected: _action == filter,
                          onTap: () {
                            if (_action == filter) return;
                            setState(() => _action = filter);
                          },
                        ),
                        const SizedBox(width: 8),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                _buildList(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildList() {
    final p = context.palette;
    if (_loading) {
      return Column(
        children: [
          for (var i = 0; i < 5; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: SurfaceCard(
                padding: const EdgeInsets.all(16),
                radius: 18,
                child: Row(
                  children: [
                    const SkeletonBox(width: 42, height: 42, radius: 13),
                    const SizedBox(width: 13),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: const [
                          SkeletonBox(width: 120, height: 11),
                          SizedBox(height: 8),
                          SkeletonBox(width: 260, height: 15),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      );
    }
    if (_error != null && _items.isEmpty) {
      return ErrorView(message: _error!, onRetry: _loadFirst);
    }
    if (_items.isEmpty) {
      return EmptyState(
        icon: Icons.history_toggle_off_rounded,
        title: context.tr('history_empty_title'),
        subtitle: context.tr('history_empty_sub'),
        actionLabel: context.tr('favorites_explore'),
        onAction: () => context.go('/'),
        accent: const Color(0xFF10B981),
      );
    }
    return Column(
      children: [
        for (final item in _items)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _HistoryTile(
              item: item,
              onTap: () => context.push('/torrent/${item.torrent.infoHash}'),
            ),
          ),
        if (_items.length < _total) ...[
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _loadingMore ? null : _loadMore,
            icon: _loadingMore
                ? SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: p.primary))
                : const Icon(Icons.expand_more_rounded, size: 20),
            label: Text(context.tr('load_more')),
            style: OutlinedButton.styleFrom(backgroundColor: p.surface, padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 14)),
          ),
        ],
      ],
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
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
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Text(
            label,
            style: TextStyle(fontSize: 13, fontWeight: selected ? FontWeight.w800 : FontWeight.w600, color: selected ? Colors.white : p.ink),
          ),
        ),
      ),
    );
  }
}

class _HistoryTile extends StatelessWidget {
  const _HistoryTile({required this.item, required this.onTap});
  final HistoryItem item;
  final VoidCallback onTap;

  Color _color(String action) {
    switch (action) {
      case 'magnet':
        return const Color(0xFF0EA5E9);
      case 'download':
        return const Color(0xFF10B981);
      case 'play':
        return const Color(0xFF8B5CF6);
      default:
        return const Color(0xFF6366F1);
    }
  }

  IconData _icon(String action) {
    switch (action) {
      case 'magnet':
        return Icons.link_rounded;
      case 'download':
        return Icons.file_download_outlined;
      case 'play':
        return Icons.play_circle_outline_rounded;
      default:
        return Icons.visibility_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = item.torrent;
    final color = _color(item.action);
    return Material(
      color: p.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: p.border),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 13, 12, 13),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: p.isDark ? 0.2 : 0.11),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(_icon(item.action), color: color, size: 20),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          context.tr('history_action_${item.action}'),
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: color, letterSpacing: 0.1),
                        ),
                        const SizedBox(width: 7),
                        Container(width: 3, height: 3, decoration: BoxDecoration(color: p.inkFaint, shape: BoxShape.circle)),
                        const SizedBox(width: 7),
                        Flexible(
                          child: Text(
                            timeAgo(context, item.createdAt),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, color: p.inkFaint, fontWeight: FontWeight.w500),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      t.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: p.ink, height: 1.35),
                    ),
                    const SizedBox(height: 5),
                    Row(
                      children: [
                        Icon(categoryIcon(t.category), size: 13, color: categoryColor(t.category)),
                        const SizedBox(width: 5),
                        Text(categoryLabel(context, t.category), style: TextStyle(fontSize: 12, color: p.inkSoft, fontWeight: FontWeight.w600)),
                        const SizedBox(width: 10),
                        Text(formatBytes(t.sizeBytes), style: TextStyle(fontSize: 12, color: p.inkSoft, fontWeight: FontWeight.w600)),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(Icons.chevron_right_rounded, color: p.inkFaint, size: 22),
            ],
          ),
        ),
      ),
    );
  }
}
