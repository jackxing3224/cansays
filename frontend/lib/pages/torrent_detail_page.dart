import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../core/app_state.dart';
import '../core/error_text.dart';
import '../core/formatters.dart';
import '../core/models.dart';
import '../core/theme.dart';
import '../l10n/app_localizations.dart';
import '../widgets/top_actions.dart';
import '../widgets/torrent_actions.dart';
import '../widgets/ui.dart';

int _primaryDownloadIndex(TorrentDetailModel detail) {
  final primary = detail.torrent.primaryFileIndex;
  if (primary != null) return primary;
  if (detail.files.isEmpty) return 0;
  final largest = detail.files.reduce((a, b) => a.sizeBytes >= b.sizeBytes ? a : b);
  return largest.fileIndex;
}

/// Audio extensions streamable through the player (mirrors the backend's
/// audio category; exotic codecs fall back to the player's error view).
const Set<String> kPlayableAudioExtensions = {
  'mp3', 'flac', 'wav', 'aac', 'ogg', 'm4a', 'wma', 'ape', 'opus', 'alac', 'aiff', 'dsf',
};

bool _isPlayableMediaFile(TorrentFileModel file) =>
    file.isVideo || kPlayableAudioExtensions.contains(file.extension.toLowerCase());

class TorrentDetailPage extends StatefulWidget {
  const TorrentDetailPage({super.key, required this.infoHash});
  final String infoHash;

  @override
  State<TorrentDetailPage> createState() => _TorrentDetailPageState();
}

class _TorrentDetailPageState extends State<TorrentDetailPage> {
  TorrentDetailModel? _detail;
  bool _loading = true;
  String? _error;
  bool _favoriteBusy = false;
  bool _showAllFiles = false;
  bool _showAllTrackers = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool showLoading = true}) async {
    if (showLoading) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final state = context.read<AppState>();
      final detail = await state.api.getTorrent(widget.infoHash, token: state.token);
      if (!mounted) return;
      if (state.isLoggedIn) state.markHistoryChanged();
      setState(() {
        _detail = detail;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = localizedError(context, e);
      });
    }
  }

  void _goBack() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/');
    }
  }

  void _showSnack(String message) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _toggleFavorite() async {
    final detail = _detail;
    if (detail == null || _favoriteBusy) return;
    final state = context.read<AppState>();
    if (!state.isLoggedIn) {
      _showSnack(context.tr('detail_login_to_favorite'));
      final next = Uri.encodeComponent('/torrent/${detail.torrent.infoHash}');
      await context.push('/login?next=$next');
      if (mounted) await _load(showLoading: false);
      return;
    }
    setState(() => _favoriteBusy = true);
    try {
      final result = detail.isFavorite
          ? await state.api.removeFavorite(state.token!, detail.torrent.infoHash)
          : await state.api.addFavorite(state.token!, detail.torrent.infoHash);
      if (!mounted) return;
      setState(() {
        _detail = TorrentDetailModel(
          torrent: detail.torrent.copyWith(favoriteCount: result.favoriteCount),
          files: detail.files,
          trackers: detail.trackers,
          isFavorite: result.isFavorite,
          comment: detail.comment,
          createdBy: detail.createdBy,
          publisher: detail.publisher,
        );
        _favoriteBusy = false;
      });
      state.markFavoritesChanged();
      _showSnack(context.tr(result.isFavorite ? 'favorites_added' : 'favorites_removed'));
    } catch (e) {
      if (!mounted) return;
      setState(() => _favoriteBusy = false);
      _showSnack(localizedError(context, e));
    }
  }

  void _play({int? fileIndex}) {
    final detail = _detail;
    if (detail == null) return;
    final index = fileIndex ?? detail.torrent.primaryFileIndex ?? 0;
    final state = context.read<AppState>();
    if (state.isLoggedIn) {
      unawaited(state.api.track(detail.torrent.infoHash, 'play', token: state.token));
      state.markHistoryChanged();
    }
    context.push('/watch/${detail.torrent.infoHash}?file=$index');
  }

  Future<void> _copyHash() async {
    final hash = _detail?.torrent.infoHash;
    if (hash == null) return;
    await Clipboard.setData(ClipboardData(text: hash));
    if (mounted) _showSnack(context.tr('detail_hash_copied'));
  }

  String _sourceLabel(BuildContext context, String source) {
    switch (source) {
      case 'demo':
        return context.tr('detail_source_demo');
      case 'sample':
        return context.tr('detail_source_sample');
      default:
        return context.tr('detail_source_dht');
    }
  }

  IconData _fileIcon(TorrentFileModel file) {
    if (file.isVideo) return Icons.movie_rounded;
    switch (file.extension) {
      case 'srt':
      case 'ass':
      case 'vtt':
      case 'sub':
        return Icons.subtitles_rounded;
      case 'jpg':
      case 'jpeg':
      case 'png':
      case 'webp':
      case 'gif':
        return Icons.image_rounded;
      case 'pdf':
      case 'epub':
      case 'mobi':
      case 'doc':
      case 'docx':
      case 'txt':
      case 'md':
        return Icons.description_rounded;
      case 'mp3':
      case 'flac':
      case 'wav':
      case 'aac':
      case 'ogg':
      case 'oga':
      case 'opus':
      case 'm4a':
      case 'm4b':
      case 'wma':
      case 'ape':
      case 'alac':
      case 'aiff':
      case 'dsf':
        return Icons.audiotrack_rounded;
      case 'zip':
      case 'rar':
      case '7z':
      case 'tar':
      case 'gz':
        return Icons.folder_zip_rounded;
      default:
        return Icons.insert_drive_file_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          SecondaryTopBar(onBack: _goBack),
          Expanded(child: _buildBody()),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && _detail == null) {
      return ErrorView(message: _error!, onRetry: _load);
    }
    final detail = _detail;
    if (detail == null) {
      return ErrorView(message: context.tr('generic_error'), onRetry: _load);
    }
    final t = detail.torrent;

    return SingleChildScrollView(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final wide = width >= 920;
          final pad = width >= 980 ? 28.0 : 16.0;
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1240),
              child: Padding(
                padding: EdgeInsets.fromLTRB(pad, wide ? 26 : 16, pad, 48),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _HeaderCard(
                      detail: detail,
                      favoriteBusy: _favoriteBusy,
                      onPlay: () => _play(),
                      onToggleFavorite: _toggleFavorite,
                      sourceLabel: _sourceLabel(context, t.source),
                    ),
                    if (t.isDemo) ...[
                      const SizedBox(height: 14),
                      _NoticeBanner(
                        icon: Icons.science_outlined,
                        color: context.palette.warning,
                        text: context.tr('detail_demo_banner'),
                      ),
                    ],
                    const SizedBox(height: 14),
                    _NoticeBanner(
                      icon: t.isVideo
                          ? Icons.info_outline_rounded
                          : (detail.files.any(_isPlayableMediaFile)
                              ? Icons.graphic_eq_rounded
                              : Icons.lightbulb_outline_rounded),
                      color: t.isVideo ? context.palette.primary : context.palette.secondary,
                      text: context.tr(
                        (t.isVideo || detail.files.any(_isPlayableMediaFile))
                            ? 'detail_stream_tip'
                            : 'detail_non_video_tip',
                      ),
                    ),
                    const SizedBox(height: 20),
                    if (wide)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 7, child: _buildMainColumn(detail)),
                          const SizedBox(width: 20),
                          Expanded(flex: 4, child: _buildSideColumn(detail)),
                        ],
                      )
                    else ...[
                      _buildMainColumn(detail),
                      const SizedBox(height: 16),
                      _buildSideColumn(detail),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildMainColumn(TorrentDetailModel detail) {
    final files = detail.files;
    final visibleFiles = _showAllFiles ? files : files.take(12).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SurfaceCard(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.folder_open_rounded, size: 20, color: context.palette.primary),
                  const SizedBox(width: 9),
                  Text(context.tr('detail_file_list'), style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(width: 10),
                  InfoPill(icon: Icons.insert_drive_file_outlined, label: '${files.length}', dense: true),
                ],
              ),
              const SizedBox(height: 8),
              for (var i = 0; i < visibleFiles.length; i++) ...[
                if (i > 0) Divider(color: context.palette.border.withValues(alpha: 0.7)),
                _FileRow(
                  file: visibleFiles[i],
                  icon: _fileIcon(visibleFiles[i]),
                  playLabel: context.tr('detail_play_file'),
                  downloadTooltip: context.tr('detail_download_file'),
                  onPlay: _isPlayableMediaFile(visibleFiles[i])
                      ? () => _play(fileIndex: visibleFiles[i].fileIndex)
                      : null,
                  onDownload: () => downloadFileDirect(context, detail.torrent, visibleFiles[i].fileIndex),
                ),
              ],
              if (files.length > 12)
                Center(
                  child: TextButton.icon(
                    onPressed: () => setState(() => _showAllFiles = !_showAllFiles),
                    icon: Icon(_showAllFiles ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 18),
                    label: Text(context.tr(_showAllFiles ? 'action_show_less' : 'action_see_all')),
                  ),
                )
              else
                const SizedBox(height: 6),
            ],
          ),
        ),
        if (detail.comment != null && detail.comment!.trim().isNotEmpty) ...[
          const SizedBox(height: 16),
          SurfaceCard(
            padding: const EdgeInsets.all(22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.notes_rounded, size: 20, color: context.palette.primary),
                    const SizedBox(width: 9),
                    Text(context.tr('detail_about'), style: Theme.of(context).textTheme.titleLarge),
                  ],
                ),
                const SizedBox(height: 12),
                Text(detail.comment!, style: Theme.of(context).textTheme.bodyLarge?.copyWith(color: context.palette.inkSoft, fontSize: 15)),
                if (detail.createdBy != null) ...[
                  const SizedBox(height: 12),
                  Text('${context.tr('detail_source')}: ${detail.createdBy}', style: Theme.of(context).textTheme.bodySmall),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildSideColumn(TorrentDetailModel detail) {
    final t = detail.torrent;
    final p = context.palette;
    final trackers = detail.trackers;
    final visibleTrackers = _showAllTrackers ? trackers : trackers.take(4).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SurfaceCard(
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(context.tr('detail_infohash'), style: Theme.of(context).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w800, letterSpacing: 0.3)),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                decoration: BoxDecoration(
                  color: p.isDark ? p.surfaceAlt : p.bg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: p.border),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: SelectableText(
                        t.infoHash,
                        style: TextStyle(
                          fontFamily: 'Consolas',
                          fontFamilyFallback: const ['Menlo', 'monospace'],
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: p.inkSoft,
                          height: 1.45,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Tooltip(
                      message: context.tr('action_copy'),
                      child: InkWell(
                        onTap: _copyHash,
                        borderRadius: BorderRadius.circular(9),
                        child: Padding(
                          padding: const EdgeInsets.all(6),
                          child: Icon(Icons.copy_rounded, size: 17, color: p.primary),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              _InfoRow(label: context.tr('detail_size'), value: formatBytes(t.sizeBytes)),
              _InfoRow(label: context.tr('detail_category'), value: categoryLabel(context, t.category)),
              _InfoRow(label: context.tr('detail_files'), value: '${t.fileCount}'),
              _InfoRow(label: context.tr('detail_discovered'), value: formatDate(t.discoveredAt)),
              if (t.publishedAt != null) _InfoRow(label: context.tr('detail_published'), value: formatDate(t.publishedAt)),
              _InfoRow(label: context.tr('detail_source'), value: _sourceLabel(context, t.source), last: true),
            ],
          ),
        ),
        if (trackers.isNotEmpty) ...[
          const SizedBox(height: 16),
          SurfaceCard(
            padding: const EdgeInsets.all(22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.hub_rounded, size: 20, color: p.secondary),
                    const SizedBox(width: 9),
                    Text(context.tr('detail_trackers'), style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(width: 9),
                    InfoPill(icon: Icons.travel_explore_rounded, label: '${trackers.length}', dense: true),
                  ],
                ),
                const SizedBox(height: 12),
                for (final tracker in visibleTrackers)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 9),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          margin: const EdgeInsets.only(top: 6),
                          width: 5,
                          height: 5,
                          decoration: BoxDecoration(color: p.secondary, shape: BoxShape.circle),
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Text(
                            tracker,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              height: 1.45,
                              color: p.inkSoft,
                              fontFamily: 'Consolas',
                              fontFamilyFallback: const ['Menlo', 'monospace'],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (trackers.length > 4)
                  TextButton(
                    onPressed: () => setState(() => _showAllTrackers = !_showAllTrackers),
                    style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(0, 32)),
                    child: Text(context.tr(_showAllTrackers ? 'action_show_less' : 'action_see_all')),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _HeaderCard extends StatelessWidget {
  const _HeaderCard({
    required this.detail,
    required this.favoriteBusy,
    required this.onPlay,
    required this.onToggleFavorite,
    required this.sourceLabel,
  });

  final TorrentDetailModel detail;
  final bool favoriteBusy;
  final VoidCallback onPlay;
  final VoidCallback onToggleFavorite;
  final String sourceLabel;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = detail.torrent;
    final narrow = MediaQuery.sizeOf(context).width < 600;
    return SurfaceCard(
      padding: EdgeInsets.all(narrow ? 20 : 28),
      radius: 26,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              CategoryBadge(category: t.category),
              if (t.isDemo) const DemoBadge(),
              InfoPill(icon: Icons.hub_rounded, label: sourceLabel, dense: true),
              if (t.extension.isNotEmpty) InfoPill(icon: Icons.sell_outlined, label: t.extension.toUpperCase(), dense: true),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            t.name,
            style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  fontSize: narrow ? 24 : 32,
                  height: 1.22,
                  letterSpacing: -0.8,
                ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              InfoPill(icon: Icons.sd_storage_rounded, label: formatBytes(t.sizeBytes)),
              InfoPill(icon: Icons.folder_copy_outlined, label: context.tr(t.fileCount == 1 ? 'card_files_one' : 'card_files', {'count': t.fileCount})),
              InfoPill(icon: Icons.schedule_rounded, label: timeAgo(context, t.discoveredAt)),
              InfoPill(icon: Icons.visibility_outlined, label: formatCount(t.viewCount)),
              InfoPill(icon: Icons.download_rounded, label: formatCount(t.downloadCount)),
              InfoPill(icon: Icons.bolt_rounded, label: formatCount(t.seeders), color: p.warning),
            ],
          ),
          const SizedBox(height: 22),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (t.canStream)
                GradientButton(
                  label: context.tr('detail_play'),
                  icon: Icons.play_arrow_rounded,
                  expand: false,
                  height: 50,
                  onPressed: onPlay,
                ),
              FilledButton.icon(
                onPressed: t.hasTorrent ? () => downloadTorrentFile(context, t) : null,
                icon: const Icon(Icons.file_download_outlined, size: 19),
                label: Text(context.tr('detail_download')),
                style: FilledButton.styleFrom(
                  backgroundColor: t.canStream ? p.surfaceAlt : p.primary,
                  foregroundColor: t.canStream ? p.ink : Colors.white,
                  side: t.canStream ? BorderSide(color: p.border) : null,
                  minimumSize: const Size(0, 50),
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                ),
              ),
              if (detail.files.isNotEmpty)
                OutlinedButton.icon(
                  onPressed: t.hasTorrent
                      ? () => downloadFileDirect(context, t, _primaryDownloadIndex(detail))
                      : null,
                  icon: const Icon(Icons.download_rounded, size: 19),
                  label: Text(context.tr('detail_download_file')),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 50),
                    padding: const EdgeInsets.symmetric(horizontal: 17),
                    backgroundColor: p.surface,
                  ),
                ),
              OutlinedButton.icon(
                onPressed: () => copyMagnetLink(context, t),
                icon: const Icon(Icons.link_rounded, size: 19),
                label: Text(context.tr('detail_copy_magnet')),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 50),
                  padding: const EdgeInsets.symmetric(horizontal: 17),
                  backgroundColor: p.surface,
                ),
              ),
              OutlinedButton.icon(
                onPressed: () => openMagnetLink(context, t),
                icon: const Icon(Icons.open_in_new_rounded, size: 18),
                label: Text(context.tr('detail_open_magnet')),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 50),
                  padding: const EdgeInsets.symmetric(horizontal: 17),
                  backgroundColor: p.surface,
                ),
              ),
              OutlinedButton.icon(
                onPressed: favoriteBusy ? null : onToggleFavorite,
                icon: favoriteBusy
                    ? SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2, color: p.primary),
                      )
                    : Icon(
                        detail.isFavorite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                        size: 19,
                        color: detail.isFavorite ? const Color(0xFFE5487C) : p.inkSoft,
                      ),
                label: Text(
                  detail.isFavorite
                      ? '${context.tr('detail_favorited')} · ${detail.torrent.favoriteCount}'
                      : context.tr('detail_favorite'),
                ),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 50),
                  padding: const EdgeInsets.symmetric(horizontal: 17),
                  backgroundColor: detail.isFavorite ? const Color(0xFFE5487C).withValues(alpha: 0.08) : p.surface,
                  foregroundColor: detail.isFavorite ? const Color(0xFFD6336C) : p.ink,
                  side: BorderSide(color: detail.isFavorite ? const Color(0xFFE5487C).withValues(alpha: 0.4) : p.border, width: 1.2),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _NoticeBanner extends StatelessWidget {
  const _NoticeBanner({required this.icon, required this.color, required this.text});
  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      decoration: BoxDecoration(
        color: color.withValues(alpha: p.isDark ? 0.14 : 0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.22)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(icon, size: 19, color: color),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Text(
              text,
              style: TextStyle(fontSize: 13.5, height: 1.55, color: p.inkSoft, fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }
}

class _FileRow extends StatelessWidget {
  const _FileRow({
    required this.file,
    required this.icon,
    required this.playLabel,
    required this.downloadTooltip,
    this.onPlay,
    this.onDownload,
  });
  final TorrentFileModel file;
  final IconData icon;
  final String playLabel;
  final String downloadTooltip;
  final VoidCallback? onPlay;
  final VoidCallback? onDownload;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final accent = file.isVideo ? p.primary : p.inkFaint;
    final normalized = file.path.replaceAll('\\', '/');
    final slash = normalized.lastIndexOf('/');
    final directory = slash >= 0 ? normalized.substring(0, slash) : '';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: p.isDark ? 0.2 : 0.1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, size: 20, color: accent),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  file.fileName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: p.ink),
                ),
                if (directory.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    directory,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: p.inkFaint),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(
            formatBytes(file.sizeBytes),
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: p.inkSoft),
          ),
          if (onDownload != null) ...[
            const SizedBox(width: 8),
            Tooltip(
              message: downloadTooltip,
              child: Material(
                color: p.surfaceAlt,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                  side: BorderSide(color: p.border),
                ),
                child: InkWell(
                  onTap: onDownload,
                  borderRadius: BorderRadius.circular(10),
                  child: SizedBox(
                    width: 32,
                    height: 32,
                    child: Icon(Icons.download_rounded, size: 18, color: p.inkSoft),
                  ),
                ),
              ),
            ),
          ],
          if (onPlay != null) ...[
            const SizedBox(width: 8),
            Material(
              color: p.primarySoft,
              borderRadius: BorderRadius.circular(10),
              child: InkWell(
                onTap: onPlay,
                borderRadius: BorderRadius.circular(10),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.play_arrow_rounded, size: 16, color: p.primary),
                      const SizedBox(width: 2),
                      Text(playLabel, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: p.primary)),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value, this.last = false});
  final String label;
  final String value;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: EdgeInsets.only(bottom: last ? 0 : 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Text(label, style: TextStyle(fontSize: 13.5, color: p.inkFaint, fontWeight: FontWeight.w500))),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: TextStyle(fontSize: 13.5, color: p.ink, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}
