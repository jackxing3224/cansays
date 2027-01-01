// Data models matching the Cansays FastAPI responses.

int _asInt(dynamic value, [int fallback = 0]) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value) ?? fallback;
  return fallback;
}

bool _asBool(dynamic value, [bool fallback = false]) {
  if (value is bool) return value;
  if (value is num) return value != 0;
  return fallback;
}

DateTime? _asDate(dynamic value) {
  if (value == null) return null;
  if (value is DateTime) return value;
  return DateTime.tryParse(value.toString());
}

List<String> _asStringList(dynamic value) {
  if (value is List) return value.map((e) => e.toString()).toList();
  return const [];
}

class UserModel {
  const UserModel({
    required this.id,
    required this.email,
    required this.nickname,
    required this.locale,
    required this.emailVerified,
    this.createdAt,
  });

  final int id;
  final String email;
  final String nickname;
  final String locale;
  final bool emailVerified;
  final DateTime? createdAt;

  factory UserModel.fromJson(Map<String, dynamic> json) => UserModel(
        id: _asInt(json['id']),
        email: (json['email'] ?? '').toString(),
        nickname: (json['nickname'] ?? '').toString(),
        locale: (json['locale'] ?? 'en').toString(),
        emailVerified: _asBool(json['email_verified'], true),
        createdAt: _asDate(json['created_at']),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'email': email,
        'nickname': nickname,
        'locale': locale,
        'email_verified': emailVerified,
        'created_at': createdAt?.toUtc().toIso8601String(),
      };

  String get displayName => nickname.trim().isNotEmpty ? nickname.trim() : email.split('@').first;

  String get initial {
    final name = displayName.trim();
    return name.isEmpty ? '?' : name.charactersFirst.toUpperCase();
  }
}

extension on String {
  String get charactersFirst => isEmpty ? '' : substring(0, 1);
}

class AuthResult {
  const AuthResult({required this.accessToken, required this.expiresIn, required this.user});
  final String accessToken;
  final int expiresIn;
  final UserModel user;

  factory AuthResult.fromJson(Map<String, dynamic> json) => AuthResult(
        accessToken: (json['access_token'] ?? '').toString(),
        expiresIn: _asInt(json['expires_in']),
        user: UserModel.fromJson(Map<String, dynamic>.from(json['user'] as Map? ?? const {})),
      );
}

class SendCodeResult {
  const SendCodeResult({
    required this.message,
    required this.expiresIn,
    required this.resendAfter,
    required this.delivery,
    this.devCode,
  });

  final String message;
  final int expiresIn;
  final int resendAfter;
  final String delivery;
  final String? devCode;

  bool get isConsoleDelivery => delivery == 'console' && devCode != null && devCode!.isNotEmpty;

  factory SendCodeResult.fromJson(Map<String, dynamic> json) => SendCodeResult(
        message: (json['message'] ?? '').toString(),
        expiresIn: _asInt(json['expires_in'], 600),
        resendAfter: _asInt(json['resend_after'], 60),
        delivery: (json['delivery'] ?? 'smtp').toString(),
        devCode: json['dev_code']?.toString(),
      );
}

class MeResult {
  const MeResult({required this.user, required this.favoriteCount, required this.historyCount});
  final UserModel user;
  final int favoriteCount;
  final int historyCount;

  factory MeResult.fromJson(Map<String, dynamic> json) => MeResult(
        user: UserModel.fromJson(Map<String, dynamic>.from(json['user'] as Map? ?? const {})),
        favoriteCount: _asInt(json['favorite_count']),
        historyCount: _asInt(json['history_count']),
      );
}

class TorrentModel {
  const TorrentModel({
    required this.id,
    required this.infoHash,
    required this.name,
    required this.category,
    required this.extension,
    required this.sizeBytes,
    required this.fileCount,
    required this.isVideo,
    required this.primaryFileIndex,
    required this.magnet,
    required this.canStream,
    required this.hasTorrent,
    required this.seeders,
    required this.leechers,
    required this.downloadCount,
    required this.viewCount,
    required this.favoriteCount,
    required this.source,
    required this.isDemo,
    required this.discoveredAt,
    this.publishedAt,
    this.lastSeenAt,
  });

  final int id;
  final String infoHash;
  final String name;
  final String category;
  final String extension;
  final int sizeBytes;
  final int fileCount;
  final bool isVideo;
  final int? primaryFileIndex;
  final String magnet;
  final bool canStream;
  final bool hasTorrent;
  final int seeders;
  final int leechers;
  final int downloadCount;
  final int viewCount;
  final int favoriteCount;
  final String source;
  final bool isDemo;
  final DateTime discoveredAt;
  final DateTime? publishedAt;
  final DateTime? lastSeenAt;

  factory TorrentModel.fromJson(Map<String, dynamic> json) => TorrentModel(
        id: _asInt(json['id']),
        infoHash: (json['info_hash'] ?? '').toString(),
        name: (json['name'] ?? '').toString(),
        category: (json['category'] ?? 'other').toString(),
        extension: (json['extension'] ?? '').toString(),
        sizeBytes: _asInt(json['size_bytes']),
        fileCount: _asInt(json['file_count']),
        isVideo: _asBool(json['is_video']),
        primaryFileIndex: json['primary_file_index'] == null ? null : _asInt(json['primary_file_index']),
        magnet: (json['magnet'] ?? '').toString(),
        canStream: _asBool(json['can_stream']),
        hasTorrent: _asBool(json['has_torrent']),
        seeders: _asInt(json['seeders']),
        leechers: _asInt(json['leechers']),
        downloadCount: _asInt(json['download_count']),
        viewCount: _asInt(json['view_count']),
        favoriteCount: _asInt(json['favorite_count']),
        source: (json['source'] ?? 'dht').toString(),
        isDemo: _asBool(json['is_demo']),
        discoveredAt: _asDate(json['discovered_at']) ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
        publishedAt: _asDate(json['published_at']),
        lastSeenAt: _asDate(json['last_seen_at']),
      );

  TorrentModel copyWith({int? favoriteCount, int? viewCount, int? downloadCount}) => TorrentModel(
        id: id,
        infoHash: infoHash,
        name: name,
        category: category,
        extension: extension,
        sizeBytes: sizeBytes,
        fileCount: fileCount,
        isVideo: isVideo,
        primaryFileIndex: primaryFileIndex,
        magnet: magnet,
        canStream: canStream,
        hasTorrent: hasTorrent,
        seeders: seeders,
        leechers: leechers,
        downloadCount: downloadCount ?? this.downloadCount,
        viewCount: viewCount ?? this.viewCount,
        favoriteCount: favoriteCount ?? this.favoriteCount,
        source: source,
        isDemo: isDemo,
        discoveredAt: discoveredAt,
        publishedAt: publishedAt,
        lastSeenAt: lastSeenAt,
      );
}

class TorrentFileModel {
  const TorrentFileModel({
    required this.fileIndex,
    required this.path,
    required this.sizeBytes,
    required this.extension,
    required this.isVideo,
  });

  final int fileIndex;
  final String path;
  final int sizeBytes;
  final String extension;
  final bool isVideo;

  factory TorrentFileModel.fromJson(Map<String, dynamic> json) => TorrentFileModel(
        fileIndex: _asInt(json['file_index']),
        path: (json['path'] ?? '').toString(),
        sizeBytes: _asInt(json['size_bytes']),
        extension: (json['extension'] ?? '').toString(),
        isVideo: _asBool(json['is_video']),
      );

  String get fileName {
    final normalized = path.replaceAll('\\', '/');
    final index = normalized.lastIndexOf('/');
    return index >= 0 ? normalized.substring(index + 1) : normalized;
  }
}

class TorrentDetailModel {
  const TorrentDetailModel({
    required this.torrent,
    required this.files,
    required this.trackers,
    required this.isFavorite,
    this.comment,
    this.createdBy,
    this.publisher,
  });

  final TorrentModel torrent;
  final List<TorrentFileModel> files;
  final List<String> trackers;
  final bool isFavorite;
  final String? comment;
  final String? createdBy;
  final String? publisher;

  factory TorrentDetailModel.fromJson(Map<String, dynamic> json) => TorrentDetailModel(
        torrent: TorrentModel.fromJson(json),
        files: ((json['files'] as List?) ?? const [])
            .map((e) => TorrentFileModel.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        trackers: _asStringList(json['trackers']),
        isFavorite: _asBool(json['is_favorite']),
        comment: json['comment']?.toString(),
        createdBy: json['created_by']?.toString(),
        publisher: json['publisher']?.toString(),
      );

  List<TorrentFileModel> get videoFiles => files.where((f) => f.isVideo).toList();
}

class TorrentPage {
  const TorrentPage({
    required this.items,
    required this.total,
    required this.page,
    required this.pageSize,
    required this.hasMore,
  });

  final List<TorrentModel> items;
  final int total;
  final int page;
  final int pageSize;
  final bool hasMore;

  factory TorrentPage.fromJson(Map<String, dynamic> json) => TorrentPage(
        items: ((json['items'] as List?) ?? const [])
            .map((e) => TorrentModel.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        total: _asInt(json['total']),
        page: _asInt(json['page'], 1),
        pageSize: _asInt(json['page_size'], 20),
        hasMore: _asBool(json['has_more']),
      );
}

class FavoriteItem {
  const FavoriteItem({required this.createdAt, required this.torrent});
  final DateTime? createdAt;
  final TorrentModel torrent;

  factory FavoriteItem.fromJson(Map<String, dynamic> json) => FavoriteItem(
        createdAt: _asDate(json['created_at']),
        torrent: TorrentModel.fromJson(Map<String, dynamic>.from(json['torrent'] as Map? ?? const {})),
      );
}

class FavoritesPage {
  const FavoritesPage({required this.items, required this.total});
  final List<FavoriteItem> items;
  final int total;

  factory FavoritesPage.fromJson(Map<String, dynamic> json) => FavoritesPage(
        items: ((json['items'] as List?) ?? const [])
            .map((e) => FavoriteItem.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        total: _asInt(json['total']),
      );
}

class HistoryItem {
  const HistoryItem({required this.action, required this.createdAt, required this.torrent});
  final String action;
  final DateTime? createdAt;
  final TorrentModel torrent;

  factory HistoryItem.fromJson(Map<String, dynamic> json) => HistoryItem(
        action: (json['action'] ?? 'view').toString(),
        createdAt: _asDate(json['created_at']),
        torrent: TorrentModel.fromJson(Map<String, dynamic>.from(json['torrent'] as Map? ?? const {})),
      );
}

class HistoryPage {
  const HistoryPage({required this.items, required this.total});
  final List<HistoryItem> items;
  final int total;

  factory HistoryPage.fromJson(Map<String, dynamic> json) => HistoryPage(
        items: ((json['items'] as List?) ?? const [])
            .map((e) => HistoryItem.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        total: _asInt(json['total']),
      );
}

class CrawlerStatusModel {
  const CrawlerStatusModel({required this.running, this.nodesCount = 0, this.totalRequests = 0, this.newHashes = 0, this.metadataOk = 0});

  final bool running;
  final int nodesCount;
  final int totalRequests;
  final int newHashes;
  final int metadataOk;

  factory CrawlerStatusModel.fromJson(Map<String, dynamic> json) => CrawlerStatusModel(
        running: _asBool(json['running']),
        nodesCount: _asInt(json['nodes_count']),
        totalRequests: _asInt(json['total_requests']),
        newHashes: _asInt(json['new_hashes']),
        metadataOk: _asInt(json['metadata_ok']),
      );
}

class CatalogStats {
  const CatalogStats({
    required this.totalTorrents,
    required this.videoTorrents,
    required this.totalSizeBytes,
    required this.totalFiles,
    required this.categoryCounts,
    required this.crawler,
  });

  final int totalTorrents;
  final int videoTorrents;
  final int totalSizeBytes;
  final int totalFiles;
  final Map<String, int> categoryCounts;
  final CrawlerStatusModel crawler;

  factory CatalogStats.fromJson(Map<String, dynamic> json) {
    final counts = <String, int>{};
    for (final item in (json['categories'] as List?) ?? const []) {
      final map = Map<String, dynamic>.from(item as Map);
      counts[(map['name'] ?? '').toString()] = _asInt(map['count']);
    }
    return CatalogStats(
      totalTorrents: _asInt(json['total_torrents']),
      videoTorrents: _asInt(json['video_torrents']),
      totalSizeBytes: _asInt(json['total_size_bytes']),
      totalFiles: _asInt(json['total_files']),
      categoryCounts: counts,
      crawler: CrawlerStatusModel.fromJson(
        Map<String, dynamic>.from(json['crawler'] as Map? ?? const {}),
      ),
    );
  }
}

class StreamStatusModel {
  const StreamStatusModel({
    required this.infoHash,
    required this.fileIndex,
    required this.fileName,
    required this.engine,
    required this.state,
    required this.progress,
    required this.downloadedBytes,
    required this.totalBytes,
    required this.downloadRate,
    required this.peers,
    required this.active,
    this.message,
  });

  final String infoHash;
  final int fileIndex;
  final String fileName;
  final String engine;
  final String state;
  final double progress;
  final int downloadedBytes;
  final int totalBytes;
  final int downloadRate;
  final int peers;
  final bool active;
  final String? message;

  bool get isError => state == 'error';
  bool get isReady => state == 'ready';

  factory StreamStatusModel.fromJson(Map<String, dynamic> json) => StreamStatusModel(
        infoHash: (json['info_hash'] ?? '').toString(),
        fileIndex: _asInt(json['file_index']),
        fileName: (json['file_name'] ?? '').toString(),
        engine: (json['engine'] ?? 'native').toString(),
        state: (json['state'] ?? 'idle').toString(),
        progress: (json['progress'] is num) ? (json['progress'] as num).toDouble() : double.tryParse('${json['progress']}') ?? 0,
        downloadedBytes: _asInt(json['downloaded_bytes']),
        totalBytes: _asInt(json['total_bytes']),
        downloadRate: _asInt(json['download_rate']),
        peers: _asInt(json['peers']),
        active: _asBool(json['active']),
        message: json['message']?.toString(),
      );
}
