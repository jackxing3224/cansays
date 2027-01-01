import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/api_config.dart';
import '../core/app_state.dart';
import '../core/models.dart';
import '../l10n/app_localizations.dart';

/// Copy the magnet URI to the clipboard and record it in history (best effort).
Future<void> copyMagnetLink(BuildContext context, TorrentModel torrent) async {
  final state = context.read<AppState>();
  final messenger = ScaffoldMessenger.of(context);
  final message = context.tr('detail_magnet_copied');
  await Clipboard.setData(ClipboardData(text: torrent.magnet));
  unawaited(state.api.track(torrent.infoHash, 'magnet', token: state.token));
  if (state.isLoggedIn) state.markHistoryChanged();
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(SnackBar(content: Text(message)));
}

/// Hand a magnet URI to an external BitTorrent client.
Future<void> openMagnetLink(BuildContext context, TorrentModel torrent) async {
  final state = context.read<AppState>();
  final messenger = ScaffoldMessenger.of(context);
  final failedMessage = context.tr('detail_open_failed');
  try {
    final ok = await launchUrl(Uri.parse(torrent.magnet), mode: LaunchMode.externalApplication);
    if (!ok) {
      if (context.mounted) {
        messenger.hideCurrentSnackBar();
        messenger.showSnackBar(SnackBar(content: Text(failedMessage)));
      }
      return;
    }
    unawaited(state.api.track(torrent.infoHash, 'magnet', token: state.token));
    if (state.isLoggedIn) state.markHistoryChanged();
  } catch (_) {
    if (context.mounted) {
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(SnackBar(content: Text(failedMessage)));
    }
  }
}

/// Trigger a `.torrent` file download in the browser / external handler.
Future<void> downloadTorrentFile(BuildContext context, TorrentModel torrent) async {
  final state = context.read<AppState>();
  if (!torrent.hasTorrent) {
    final messenger = ScaffoldMessenger.of(context);
    final text = context.tr('detail_no_torrent');
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text(text)));
    return;
  }
  unawaited(state.api.track(torrent.infoHash, 'download', token: state.token));
  if (state.isLoggedIn) state.markHistoryChanged();
  final url = Uri.parse(ApiConfig.torrentDownloadUrl(torrent.infoHash));
  await launchUrl(url, mode: LaunchMode.externalApplication);
}

/// Download the real file content in one step: the backend fetches pieces from
/// peers on demand and streams the file as a browser attachment.
Future<void> downloadFileDirect(BuildContext context, TorrentModel torrent, int fileIndex) async {
  final state = context.read<AppState>();
  if (!torrent.hasTorrent) {
    final messenger = ScaffoldMessenger.of(context);
    final text = context.tr('detail_no_torrent');
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text(text)));
    return;
  }
  unawaited(state.api.track(torrent.infoHash, 'download', token: state.token));
  if (state.isLoggedIn) state.markHistoryChanged();
  final url = Uri.parse(ApiConfig.fileDownloadUrl(torrent.infoHash, fileIndex));
  await launchUrl(url, mode: LaunchMode.externalApplication);
}
