import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:video_player/video_player.dart';

import '../core/api_client.dart';
import '../core/api_config.dart';
import '../core/app_state.dart';
import '../core/error_text.dart';
import '../core/formatters.dart';
import '../core/models.dart';
import '../core/theme.dart';
import '../l10n/app_localizations.dart';
import '../widgets/torrent_actions.dart';
import '../widgets/ui.dart';

const Set<String> kPlayerAudioExtensions = {
  'mp3', 'flac', 'wav', 'aac', 'ogg', 'oga', 'opus', 'm4a', 'm4b', 'wma', 'ape', 'alac', 'aiff', 'dsf',
};

const Color _kBg = Color(0xFF060A17);
const Color _kPanel = Color(0xFF101729);
const Color _kPanelAlt = Color(0xFF18213A);
const Color _kBorder = Color(0xFF253150);
const Color _kInk = Color(0xFFF2F5FF);
const Color _kSoft = Color(0xFFA9B4D0);
const Color _kFaint = Color(0xFF7B87A6);

enum _WatchPhase { preparing, starting, ready, failed }

class PlayerPage extends StatefulWidget {
  const PlayerPage({super.key, required this.infoHash, required this.fileIndex});
  final String infoHash;
  final int fileIndex;

  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage> {
  _WatchPhase _phase = _WatchPhase.preparing;
  VideoPlayerController? _controller;
  StreamStatusModel? _status;
  TorrentDetailModel? _detail;

  Timer? _pollTimer;
  Timer? _hideTimer;
  bool _pollBusy = false;
  bool _expanded = false;
  bool _controlsVisible = true;
  bool _starting = false;
  int _runToken = 0;
  String? _failCode;
  String? _failMessage;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  @override
  void dispose() {
    _runToken++;
    _pollTimer?.cancel();
    _hideTimer?.cancel();
    final controller = _controller;
    _controller = null;
    if (controller != null) {
      controller.removeListener(_onValueChanged);
      controller.dispose();
    }
    super.dispose();
  }

  // --------------------------------------------------------------- lifecycle
  Future<void> _start() async {
    final token = ++_runToken;
    _pollTimer?.cancel();
    _hideTimer?.cancel();
    _hideTimer = null;
    final old = _controller;
    _controller = null;
    if (old != null) {
      old.removeListener(_onValueChanged);
      unawaited(old.dispose());
    }
    if (mounted) {
      setState(() {
        _phase = _WatchPhase.preparing;
        _starting = false;
        _failCode = null;
        _failMessage = null;
        _controlsVisible = true;
        _status = null;
      });
    }

    _startPolling();
    final state = context.read<AppState>();
    final api = state.api;

    if (_detail == null) {
      try {
        final detail = await api.getTorrent(widget.infoHash, token: state.token);
        if (mounted && token == _runToken) setState(() => _detail = detail);
      } catch (_) {
        // Magnet actions are hidden if details cannot be loaded; playback can still work.
      }
    }
    if (!mounted || token != _runToken) return;

    try {
      final prepared = await api.prepareStream(
        widget.infoHash,
        widget.fileIndex,
        timeout: const Duration(seconds: 75),
      );
      if (!mounted || token != _runToken) return;
      if (prepared.isError) {
        _fail('STREAM_ERROR', prepared.message ?? context.tr('watch_error_title'));
        return;
      }
      setState(() => _status = prepared);
      await _attachController(token);
    } on ApiException catch (e) {
      if (!mounted || token != _runToken) return;
      _fail(e.code, localizedError(context, e));
    } catch (_) {
      if (!mounted || token != _runToken) return;
      _fail('STREAM_ERROR', context.tr('generic_error'));
    }
  }

  Future<void> _attachController(int token) async {
    if (!mounted || token != _runToken) return;
    setState(() {
      _phase = _WatchPhase.starting;
      _starting = true;
    });
    final controller = VideoPlayerController.networkUrl(
      Uri.parse(ApiConfig.streamUrl(widget.infoHash, widget.fileIndex)),
      videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
    );
    _controller = controller;
    controller.addListener(_onValueChanged);
    try {
      await controller.initialize();
    } catch (_) {
      if (!mounted || token != _runToken) {
        controller.removeListener(_onValueChanged);
        controller.dispose();
        return;
      }
      controller.removeListener(_onValueChanged);
      _fail('PLAYBACK_FAILED', context.tr('watch_format_hint'));
      return;
    }
    if (!mounted || token != _runToken) {
      controller.removeListener(_onValueChanged);
      controller.dispose();
      return;
    }
    try {
      await controller.setLooping(false);
    } catch (_) {}
    if (!mounted || token != _runToken) return;
    setState(() {
      _phase = _WatchPhase.ready;
      _starting = false;
      _controlsVisible = true;
    });
    try {
      await controller.play();
    } catch (_) {
      // Autoplay may be blocked by the browser; the big play button remains visible.
    }
  }

  void _onValueChanged() {
    final controller = _controller;
    if (controller == null || !mounted) return;
    final value = controller.value;
    if (value.hasError && _phase == _WatchPhase.ready) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _phase == _WatchPhase.ready) {
          _fail('PLAYBACK_FAILED', context.tr('watch_format_hint'));
        }
      });
      return;
    }
    if (_phase != _WatchPhase.ready) return;
    if (value.isPlaying) {
      if (_controlsVisible && (_hideTimer == null || !_hideTimer!.isActive)) {
        _scheduleHideControls();
      }
    } else {
      _hideTimer?.cancel();
      _hideTimer = null;
      if (!_controlsVisible) setState(() => _controlsVisible = true);
    }
  }

  void _scheduleHideControls() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 4), () {
      if (!mounted) return;
      final controller = _controller;
      if (controller != null && controller.value.isPlaying && _phase == _WatchPhase.ready) {
        setState(() => _controlsVisible = false);
      }
    });
  }

  void _toggleControls() {
    if (_phase != _WatchPhase.ready) return;
    if (_controlsVisible) {
      _hideTimer?.cancel();
      setState(() => _controlsVisible = false);
    } else {
      setState(() => _controlsVisible = true);
      if (_controller?.value.isPlaying == true) _scheduleHideControls();
    }
  }

  void _togglePlay() {
    final controller = _controller;
    if (controller == null || _phase != _WatchPhase.ready) return;
    if (controller.value.isPlaying) {
      controller.pause();
    } else {
      controller.play();
    }
    if (!_controlsVisible) setState(() => _controlsVisible = true);
    _scheduleHideControls();
  }

  void _fail(String code, String message) {
    _pollTimer?.cancel();
    _pollTimer = null;
    _hideTimer?.cancel();
    if (!mounted) return;
    setState(() {
      _phase = _WatchPhase.failed;
      _starting = false;
      _failCode = code;
      _failMessage = message;
    });
  }

  // ---------------------------------------------------------------- polling
  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(milliseconds: 1300), (_) => _pollStatus());
    _pollStatus();
  }

  Future<void> _pollStatus() async {
    if (_pollBusy) return;
    _pollBusy = true;
    final token = _runToken;
    try {
      final status = await context.read<AppState>().api.streamStatus(widget.infoHash, widget.fileIndex);
      if (!mounted || token != _runToken) return;
      setState(() => _status = status);
    } catch (_) {
      // Transient polling failures are ignored; the main flow reports real errors.
    } finally {
      _pollBusy = false;
    }
  }

  // ---------------------------------------------------------------- helpers
  void _goBack() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/torrent/${widget.infoHash}');
    }
  }

  void _goDetails() {
    context.pushReplacement('/torrent/${widget.infoHash}');
  }

  String get _displayName {
    final detail = _detail;
    if (detail != null) return detail.torrent.name;
    final status = _status;
    if (status != null && status.fileName.isNotEmpty) return status.fileName;
    return widget.infoHash;
  }

  bool get _isTimeoutFailure => _failCode == 'STREAM_TIMEOUT';

  // ------------------------------------------------------------------- build
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _kBg,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            if (!_expanded) _buildTopBar(),
            Expanded(
              child: _expanded
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: _buildStage(),
                      ),
                    )
                  : SingleChildScrollView(
                      padding: const EdgeInsets.only(bottom: 44),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 1240),
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(
                              MediaQuery.sizeOf(context).width >= 980 ? 28 : 12,
                              10,
                              MediaQuery.sizeOf(context).width >= 980 ? 28 : 12,
                              0,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _buildStage(),
                                const SizedBox(height: 16),
                                _buildBelowStage(),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar() {
    final wide = MediaQuery.sizeOf(context).width >= 760;
    return Padding(
      padding: EdgeInsets.fromLTRB(wide ? 22 : 10, 8, wide ? 22 : 10, 8),
      child: Row(
        children: [
          _DarkIconButton(
            icon: Icons.arrow_back_rounded,
            tooltip: context.tr('watch_back'),
            onTap: _goBack,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.tr('watch_title').toUpperCase(),
                  style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: 1.4, color: Color(0xFF7DD3FC)),
                ),
                const SizedBox(height: 2),
                Text(
                  _displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _kInk, letterSpacing: -0.2),
                ),
              ],
            ),
          ),
          if (wide) ...[
            TextButton.icon(
              onPressed: _goDetails,
              icon: const Icon(Icons.info_outline_rounded, size: 18, color: _kSoft),
              label: Text(context.tr('watch_back'), style: const TextStyle(color: _kSoft)),
            ),
            const SizedBox(width: 4),
            OutlinedButton.icon(
              onPressed: () => _showDetailsSheet(),
              icon: const Icon(Icons.tune_rounded, size: 18, color: _kInk),
              label: Text(context.tr('watch_about'), style: const TextStyle(color: _kInk)),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 42),
                padding: const EdgeInsets.symmetric(horizontal: 16),
                side: const BorderSide(color: _kBorder),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
              ),
            ),
          ] else
            _DarkIconButton(
              icon: Icons.tune_rounded,
              tooltip: context.tr('watch_about'),
              onTap: () => _showDetailsSheet(),
            ),
        ],
      ),
    );
  }

  void _showDetailsSheet() {
    final status = _status;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: _kPanel,
      showDragHandle: true,
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 2, 22, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(context.tr('watch_about'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: _kInk)),
              const SizedBox(height: 16),
              _DarkDetailRow(label: context.tr('watch_file'), value: status?.fileName ?? '—'),
              _DarkDetailRow(label: context.tr('watch_size'), value: formatBytes(status?.totalBytes)),
              _DarkDetailRow(label: context.tr('watch_engine'), value: status?.engine ?? '—'),
              _DarkDetailRow(label: context.tr('watch_status'), value: _statusLabel(context, status)),
              _DarkDetailRow(label: context.tr('detail_infohash'), value: widget.infoHash),
              const SizedBox(height: 8),
              Text(context.tr('watch_format_hint'), style: const TextStyle(color: _kFaint, fontSize: 12.5, height: 1.5)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStage() {
    final radius = BorderRadius.circular(_expanded ? 16 : 22);
    return ClipRRect(
      borderRadius: radius,
      child: Container(
        color: Colors.black,
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (_phase == _WatchPhase.ready && _controller != null) _buildVideoLayer(_controller!),
              if (_phase == _WatchPhase.preparing || _phase == _WatchPhase.starting) _buildWaitingOverlay(),
              if (_phase == _WatchPhase.failed) _buildFailureOverlay(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildVideoLayer(VideoPlayerController controller) {
    return ValueListenableBuilder<VideoPlayerValue>(
      valueListenable: controller,
      builder: (context, value, _) {
        final initialized = value.isInitialized;
        final aspect = initialized && value.aspectRatio > 0 ? value.aspectRatio : 16 / 9;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _toggleControls,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Center(
                child: initialized
                    ? AspectRatio(
                        aspectRatio: aspect,
                        child: VideoPlayer(controller),
                      )
                    : const SizedBox.shrink(),
              ),
              // Pure-audio streams have no video track: give the stage an
              // artwork-style placeholder instead of a plain black rectangle.
              if (initialized && value.size.width == 0)
                Positioned.fill(
                  child: IgnorePointer(
                    child: Container(
                      decoration: const BoxDecoration(
                        gradient: RadialGradient(
                          colors: [Color(0xFF1B2444), Color(0xFF0C1226)],
                          radius: 1.1,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 108,
                            height: 108,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: kBrandGradient,
                              boxShadow: [
                                BoxShadow(
                                  color: const Color(0xFF4F46E5).withValues(alpha: 0.35),
                                  blurRadius: 36,
                                  offset: const Offset(0, 14),
                                ),
                              ],
                            ),
                            child: const Icon(Icons.music_note_rounded, color: Colors.white, size: 52),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            _displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.86),
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              if (value.isBuffering && initialized)
                Container(
                  color: Colors.black.withValues(alpha: 0.26),
                  alignment: Alignment.center,
                  child: const _BufferingIndicator(),
                ),
              // Center play button when paused
              if (initialized && !value.isPlaying && _controlsVisible)
                Center(
                  child: Material(
                    color: Colors.black.withValues(alpha: 0.45),
                    shape: const CircleBorder(),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: _togglePlay,
                      child: const Padding(
                        padding: EdgeInsets.all(18),
                        child: Icon(Icons.play_arrow_rounded, color: Colors.white, size: 42),
                      ),
                    ),
                  ),
                ),
              // Controls overlay
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: IgnorePointer(
                  ignoring: !_controlsVisible,
                  child: AnimatedOpacity(
                    opacity: _controlsVisible ? 1 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: Container(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.bottomCenter,
                          end: Alignment.topCenter,
                          colors: [Color(0xE6000000), Color(0x99000000), Color(0x00000000)],
                          stops: [0.0, 0.55, 1.0],
                        ),
                      ),
                      padding: const EdgeInsets.fromLTRB(8, 34, 8, 4),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _PlayerSlider(controller: controller),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(4, 0, 4, 2),
                            child: Row(
                              children: [
                                _OverlayIconButton(
                                  icon: value.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                                  onTap: _togglePlay,
                                ),
                                const SizedBox(width: 2),
                                Text(
                                  '${formatDuration(value.position)} / ${formatDuration(value.duration)}',
                                  style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w600),
                                ),
                                const Spacer(),
                                _OverlayIconButton(
                                  icon: value.volume == 0 ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                                  onTap: () {
                                    controller.setVolume(value.volume == 0 ? 1.0 : 0.0);
                                  },
                                ),
                                _OverlayIconButton(
                                  icon: _expanded ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded,
                                  tooltip: context.tr(_expanded ? 'watch_collapse' : 'watch_expand'),
                                  onTap: () => setState(() => _expanded = !_expanded),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildWaitingOverlay() {
    final status = _status;
    final progress = (status?.progress ?? 0).clamp(0.0, 1.0);
    final hasProgress = progress > 0.001;
    final String title;
    if (_starting) {
      title = context.tr('watch_starting');
    } else if (status != null && (status.state == 'downloading' || hasProgress)) {
      title = context.tr('watch_buffering');
    } else {
      title = context.tr('watch_preparing');
    }
    final percent = (progress * 100).round();
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF0C1226), Color(0xFF131B38), Color(0xFF0A1B2C)],
        ),
      ),
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 540),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(
                  width: 54,
                  height: 54,
                  child: CircularProgressIndicator(strokeWidth: 3, color: Color(0xFF67E8F9), backgroundColor: Color(0x33FFFFFF)),
                ),
                const SizedBox(height: 20),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: _kInk, fontSize: 19, fontWeight: FontWeight.w800, letterSpacing: -0.3),
                ),
                const SizedBox(height: 8),
                Text(
                  _starting ? context.tr('watch_buffering') : context.tr('watch_waiting_peers'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: _kSoft, fontSize: 13.5, height: 1.55),
                ),
                if (hasProgress || (status != null && status.peers > 0)) ...[
                  const SizedBox(height: 18),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      value: hasProgress ? progress : null,
                      minHeight: 6,
                      backgroundColor: _kBorder,
                      color: const Color(0xFF22D3EE),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.center,
                    children: [
                      if (hasProgress)
                        _StreamChip(icon: Icons.sd_storage_rounded, label: context.tr('watch_progress', {'percent': percent})),
                      if (status != null)
                        _StreamChip(icon: Icons.hub_rounded, label: context.tr(status.peers == 1 ? 'watch_peers_one' : 'watch_peers', {'count': status.peers})),
                      if (status != null && status.downloadRate > 0)
                        _StreamChip(icon: Icons.south_rounded, label: formatSpeed(status.downloadRate)),
                    ],
                  ),
                ],
                const SizedBox(height: 16),
                Text(
                  context.tr('watch_format_hint'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: _kFaint, fontSize: 12, height: 1.5),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFailureOverlay() {
    final detail = _detail;
    final title = _isTimeoutFailure ? context.tr('watch_timeout_title') : context.tr('watch_error_title');
    final subtitle = _isTimeoutFailure ? context.tr('watch_timeout_sub') : (_failMessage ?? context.tr('watch_error_title'));
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF12101F), Color(0xFF101A32), Color(0xFF0A1626)],
        ),
      ),
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 58,
                  height: 58,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFFF87171).withValues(alpha: 0.14),
                    border: Border.all(color: const Color(0xFFF87171).withValues(alpha: 0.3)),
                  ),
                  child: const Icon(Icons.cloud_off_rounded, color: Color(0xFFFCA5A5), size: 28),
                ),
                const SizedBox(height: 16),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: _kInk, fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: -0.3),
                ),
                const SizedBox(height: 8),
                Text(
                  subtitle,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: _kSoft, fontSize: 13.5, height: 1.6),
                ),
                const SizedBox(height: 18),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  alignment: WrapAlignment.center,
                  children: [
                    GradientButton(
                      label: context.tr('watch_retry'),
                      icon: Icons.refresh_rounded,
                      expand: false,
                      height: 44,
                      onPressed: _start,
                    ),
                    if (detail != null) ...[
                      _DarkOutlineButton(
                        icon: Icons.link_rounded,
                        label: context.tr('watch_copy_magnet'),
                        onTap: () => copyMagnetLink(context, detail.torrent),
                      ),
                      _DarkOutlineButton(
                        icon: Icons.open_in_new_rounded,
                        label: context.tr('watch_open_magnet'),
                        onTap: () => openMagnetLink(context, detail.torrent),
                      ),
                    ],
                    _DarkOutlineButton(
                      icon: Icons.arrow_back_rounded,
                      label: context.tr('watch_back'),
                      onTap: _goDetails,
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Text(
                  context.tr('watch_format_hint'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: _kFaint, fontSize: 11.5, height: 1.5),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBelowStage() {
    final status = _status;
    final detail = _detail;
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final progress = (status?.progress ?? 0).clamp(0.0, 1.0);
    final percent = (progress * 100).round();

    final isAudioFile = _isAudioName(status?.fileName ?? detail?.torrent.name ?? '');
    final statsRow = Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        _StreamChip(icon: Icons.sensors_rounded, label: _statusLabel(context, status), accent: const Color(0xFF67E8F9)),
        _StreamChip(icon: Icons.hub_rounded, label: context.tr((status?.peers ?? 0) == 1 ? 'watch_peers_one' : 'watch_peers', {'count': status?.peers ?? 0})),
        _StreamChip(icon: Icons.south_rounded, label: formatSpeed(status?.downloadRate ?? 0)),
        _StreamChip(icon: Icons.sd_storage_rounded, label: context.tr('watch_progress', {'percent': percent})),
        if (isAudioFile)
          _StreamChip(
            icon: Icons.music_note_rounded,
            label: context.tr('watch_audio'),
            accent: const Color(0xFFF0ABFC),
          ),
      ],
    );

    final aboutCard = _DarkCard(
      title: context.tr('watch_about'),
      icon: Icons.play_circle_outline_rounded,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _displayName,
            style: const TextStyle(color: _kInk, fontSize: 17, fontWeight: FontWeight.w800, height: 1.35, letterSpacing: -0.2),
          ),
          const SizedBox(height: 12),
          _DarkDetailRow(label: context.tr('watch_file'), value: status?.fileName ?? detail?.torrent.name ?? '—'),
          _DarkDetailRow(label: context.tr('watch_size'), value: formatBytes(status?.totalBytes ?? detail?.torrent.sizeBytes)),
          _DarkDetailRow(label: context.tr('watch_engine'), value: status?.engine ?? '—'),
          _DarkDetailRow(label: context.tr('detail_infohash'), value: widget.infoHash),
          const SizedBox(height: 8),
          Text(
            context.tr('watch_format_hint'),
            style: const TextStyle(color: _kFaint, fontSize: 12.5, height: 1.55),
          ),
          if (detail != null) ...[
            const SizedBox(height: 16),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                _DarkOutlineButton(
                  icon: Icons.link_rounded,
                  label: context.tr('watch_copy_magnet'),
                  onTap: () => copyMagnetLink(context, detail.torrent),
                ),
                _DarkOutlineButton(
                  icon: Icons.file_download_outlined,
                  label: context.tr('detail_download'),
                  onTap: () => downloadTorrentFile(context, detail.torrent),
                ),
                _DarkOutlineButton(
                  icon: Icons.info_outline_rounded,
                  label: context.tr('watch_back'),
                  onTap: _goDetails,
                ),
              ],
            ),
          ],
        ],
      ),
    );

    final progressCard = _DarkCard(
      title: context.tr('watch_status'),
      icon: Icons.monitor_heart_outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _StatusDot(active: _phase == _WatchPhase.ready || _phase == _WatchPhase.preparing || _phase == _WatchPhase.starting),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _statusLabel(context, status),
                  style: const TextStyle(color: _kInk, fontSize: 15, fontWeight: FontWeight.w800),
                ),
              ),
              Text(
                '$percent%',
                style: const TextStyle(color: Color(0xFF67E8F9), fontSize: 15, fontWeight: FontWeight.w800),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: progress <= 0 ? null : progress,
              minHeight: 7,
              backgroundColor: _kBorder,
              color: const Color(0xFF22D3EE),
            ),
          ),
          const SizedBox(height: 14),
          statsRow,
          if (detail?.torrent.isDemo == true) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFFBBF24).withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFFBBF24).withValues(alpha: 0.25)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.science_outlined, size: 17, color: Color(0xFFFCD34D)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      context.tr('watch_demo_disclaimer'),
                      style: const TextStyle(color: Color(0xFFFDE68A), fontSize: 12.5, height: 1.5),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: statsRow,
        ),
        const SizedBox(height: 14),
        if (wide)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 5, child: aboutCard),
              const SizedBox(width: 16),
              Expanded(flex: 4, child: progressCard),
            ],
          )
        else ...[
          progressCard,
          const SizedBox(height: 14),
          aboutCard,
        ],
      ],
    );
  }

  bool _isAudioName(String fileName) {
    final name = fileName.replaceAll('\\', '/');
    final dot = name.lastIndexOf('.');
    if (dot < 0) return false;
    final ext = name.substring(dot + 1).toLowerCase();
    return kPlayerAudioExtensions.contains(ext);
  }

  String _statusLabel(BuildContext context, StreamStatusModel? status) {
    final state = _phase == _WatchPhase.failed ? 'error' : (status?.state ?? 'idle');
    switch (state) {
      case 'ready':
        return context.tr('watch_ready');
      case 'downloading':
        return context.tr('watch_buffering');
      case 'buffering':
        return context.tr('watch_preparing');
      case 'error':
        return context.tr('watch_error_title');
      case 'idle':
        return _phase == _WatchPhase.starting ? context.tr('watch_starting') : context.tr('watch_preparing');
      default:
        return context.tr('watch_preparing');
    }
  }
}

// ---------------------------------------------------------------- sub-widgets
class _PlayerSlider extends StatefulWidget {
  const _PlayerSlider({required this.controller});
  final VideoPlayerController controller;

  @override
  State<_PlayerSlider> createState() => _PlayerSliderState();
}

class _PlayerSliderState extends State<_PlayerSlider> {
  double? _dragValue;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<VideoPlayerValue>(
      valueListenable: widget.controller,
      builder: (context, value, _) {
        final durationMs = value.duration.inMilliseconds.toDouble();
        final maxValue = durationMs > 0 ? durationMs : 1.0;
        final positionMs = value.position.inMilliseconds.toDouble().clamp(0.0, maxValue);
        final current = _dragValue ?? positionMs;
        return SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 3.5,
            activeTrackColor: const Color(0xFF67E8F9),
            inactiveTrackColor: Colors.white.withValues(alpha: 0.24),
            thumbColor: Colors.white,
            overlayColor: Colors.white.withValues(alpha: 0.16),
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
          ),
          child: Slider(
            value: current,
            min: 0,
            max: maxValue,
            onChanged: durationMs > 0
                ? (v) => setState(() => _dragValue = v)
                : null,
            onChangeEnd: (v) async {
              setState(() => _dragValue = null);
              try {
                await widget.controller.seekTo(Duration(milliseconds: v.round()));
              } catch (_) {}
            },
          ),
        );
      },
    );
  }
}

class _BufferingIndicator extends StatelessWidget {
  const _BufferingIndicator();
  @override
  Widget build(BuildContext context) {
    return Container(
      width: 54,
      height: 54,
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.55),
        shape: BoxShape.circle,
      ),
      padding: const EdgeInsets.all(15),
      child: const CircularProgressIndicator(strokeWidth: 2.6, color: Colors.white),
    );
  }
}

class _OverlayIconButton extends StatelessWidget {
  const _OverlayIconButton({required this.icon, required this.onTap, this.tooltip});
  final IconData icon;
  final VoidCallback onTap;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final button = Material(
      color: Colors.transparent,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(7),
          child: Icon(icon, color: Colors.white, size: 23),
        ),
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip!, child: button);
  }
}

class _DarkIconButton extends StatelessWidget {
  const _DarkIconButton({required this.icon, required this.onTap, this.tooltip});
  final IconData icon;
  final VoidCallback onTap;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final button = Material(
      color: _kPanel,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(13),
        side: const BorderSide(color: _kBorder),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(13),
        child: SizedBox(width: 42, height: 42, child: Icon(icon, color: _kInk, size: 20)),
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip!, child: button);
  }
}

class _DarkOutlineButton extends StatelessWidget {
  const _DarkOutlineButton({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: _kPanelAlt,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(13),
        side: const BorderSide(color: _kBorder),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(13),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 17, color: _kInk),
              const SizedBox(width: 7),
              Text(label, style: const TextStyle(color: _kInk, fontSize: 13.5, fontWeight: FontWeight.w700)),
            ],
          ),
        ),
      ),
    );
  }
}

class _StreamChip extends StatelessWidget {
  const _StreamChip({required this.icon, required this.label, this.accent = _kSoft});
  final IconData icon;
  final String label;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
      decoration: BoxDecoration(
        color: _kPanel,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: _kBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: accent),
          const SizedBox(width: 6),
          Text(label, style: const TextStyle(color: _kSoft, fontSize: 12.5, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

class _DarkCard extends StatelessWidget {
  const _DarkCard({required this.title, required this.icon, required this.child});
  final String title;
  final IconData icon;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: _kPanel,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: _kBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 19, color: const Color(0xFF67E8F9)),
              const SizedBox(width: 9),
              Text(title, style: const TextStyle(color: _kInk, fontSize: 17, fontWeight: FontWeight.w800, letterSpacing: -0.2)),
            ],
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}

class _DarkDetailRow extends StatelessWidget {
  const _DarkDetailRow({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 96,
            child: Text(label, style: const TextStyle(color: _kFaint, fontSize: 12.5, fontWeight: FontWeight.w600)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(color: _kSoft, fontSize: 12.5, fontWeight: FontWeight.w600, height: 1.45),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusDot extends StatelessWidget {
  const _StatusDot({required this.active});
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 9,
      height: 9,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: active ? const Color(0xFF34D399) : _kFaint,
        boxShadow: active
            ? [BoxShadow(color: const Color(0xFF34D399).withValues(alpha: 0.55), blurRadius: 8, spreadRadius: 1)]
            : null,
      ),
    );
  }
}
