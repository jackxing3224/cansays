import 'package:flutter/widgets.dart';

import '../l10n/app_localizations.dart';

/// Format a byte count using compact binary units (KB/MB/GB/TB).
String formatBytes(int? bytes) {
  final value = bytes ?? 0;
  if (value <= 0) return '0 B';
  const units = ['B', 'KB', 'MB', 'GB', 'TB', 'PB'];
  var size = value.toDouble();
  var unit = 0;
  while (size >= 1024 && unit < units.length - 1) {
    size /= 1024;
    unit++;
  }
  String text;
  if (unit == 0) {
    text = size.toStringAsFixed(0);
  } else if (size >= 100) {
    text = size.toStringAsFixed(0);
  } else if (size >= 10) {
    text = size.toStringAsFixed(1);
  } else {
    text = size.toStringAsFixed(2);
  }
  if (text.contains('.')) {
    text = text.replaceFirst(RegExp(r'\.?0+$'), '');
  }
  return '$text ${units[unit]}';
}

String formatCount(int? count) {
  final value = count ?? 0;
  if (value >= 1000000000) return '${_trim(value / 1000000000)}B';
  if (value >= 1000000) return '${_trim(value / 1000000)}M';
  if (value >= 10000) return '${_trim(value / 1000)}K';
  return value.toString();
}

String _trim(double value) {
  final text = value >= 100 ? value.toStringAsFixed(0) : value.toStringAsFixed(1);
  return text.replaceFirst(RegExp(r'\.0$'), '');
}

String formatSpeed(int bytesPerSecond) {
  if (bytesPerSecond <= 0) return '0 B/s';
  return '${formatBytes(bytesPerSecond)}/s';
}

String formatDuration(Duration duration) {
  final totalSeconds = duration.inSeconds.clamp(0, 359999);
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  final mm = minutes.toString().padLeft(2, '0');
  final ss = seconds.toString().padLeft(2, '0');
  return hours > 0 ? '$hours:$mm:$ss' : '$mm:$ss';
}

String formatDate(DateTime? date) {
  if (date == null) return '—';
  final local = date.toLocal();
  final y = local.year.toString().padLeft(4, '0');
  final m = local.month.toString().padLeft(2, '0');
  final d = local.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

String timeAgo(BuildContext context, DateTime? date) {
  if (date == null) return '—';
  final diff = DateTime.now().difference(date.toLocal());
  if (diff.isNegative || diff.inMinutes < 1) return context.tr('time_just_now');
  if (diff.inMinutes < 60) return context.tr('time_minutes_ago', {'n': diff.inMinutes});
  if (diff.inHours < 24) return context.tr('time_hours_ago', {'n': diff.inHours});
  if (diff.inDays < 30) return context.tr('time_days_ago', {'n': diff.inDays});
  if (diff.inDays < 365) return context.tr('time_months_ago', {'n': diff.inDays ~/ 30});
  return context.tr('time_years_ago', {'n': diff.inDays ~/ 365});
}

String shortenHash(String hash, {int head = 10, int tail = 6}) {
  if (hash.length <= head + tail + 1) return hash;
  return '${hash.substring(0, head)}…${hash.substring(hash.length - tail)}';
}

String shortenMiddle(String text, {int max = 36}) {
  if (text.length <= max) return text;
  final keep = (max - 1) ~/ 2;
  return '${text.substring(0, keep)}…${text.substring(text.length - keep)}';
}
