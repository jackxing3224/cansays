/*!40103 SET @OLD_TIME_ZONE=@@TIME_ZONE */;
/*!40103 SET TIME_ZONE='+00:00' */;
/*!40014 SET @OLD_UNIQUE_CHECKS=@@UNIQUE_CHECKS, UNIQUE_CHECKS=0 */;
/*!40014 SET @OLD_FOREIGN_KEY_CHECKS=@@FOREIGN_KEY_CHECKS, FOREIGN_KEY_CHECKS=0 */;
/*!40101 SET @OLD_SQL_MODE=@@SQL_MODE, SQL_MODE='NO_AUTO_VALUE_ON_ZERO' */;
/*!40111 SET @OLD_SQL_NOTES=@@SQL_NOTES, SQL_NOTES=0 */;
/*!40101 SET @saved_cs_client     = @@character_set_client */;
/*!50503 SET character_set_client = utf8mb4 */;
CREATE TABLE `crawler_stats` (
  `id` int NOT NULL AUTO_INCREMENT,
  `date` date NOT NULL,
  `total_requests` bigint NOT NULL,
  `valid_requests` bigint NOT NULL,
  `new_hashes` bigint NOT NULL,
  `metadata_ok` bigint NOT NULL,
  `metadata_failed` bigint NOT NULL,
  `updated_at` datetime NOT NULL,
  PRIMARY KEY (`id`),
  UNIQUE KEY `ix_crawler_stats_date` (`date`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;
/*!40101 SET character_set_client = @saved_cs_client */;
/*!40101 SET @saved_cs_client     = @@character_set_client */;
/*!50503 SET character_set_client = utf8mb4 */;
CREATE TABLE `crawler_status` (
  `id` int NOT NULL,
  `running` tinyint(1) NOT NULL,
  `started_at` datetime DEFAULT NULL,
  `last_heartbeat_at` datetime DEFAULT NULL,
  `nodes_count` int NOT NULL,
  `queue_size` int NOT NULL,
  `metadata_pending` int NOT NULL,
  `total_requests` bigint NOT NULL,
  `valid_requests` bigint NOT NULL,
  `new_hashes` bigint NOT NULL,
  `metadata_ok` bigint NOT NULL,
  `metadata_failed` bigint NOT NULL,
  `bind_port` int NOT NULL,
  `version` varchar(32) COLLATE utf8mb4_general_ci NOT NULL,
  `updated_at` datetime NOT NULL,
  PRIMARY KEY (`id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;
/*!40101 SET character_set_client = @saved_cs_client */;
/*!40101 SET @saved_cs_client     = @@character_set_client */;
/*!50503 SET character_set_client = utf8mb4 */;
CREATE TABLE `email_verifications` (
  `id` int NOT NULL AUTO_INCREMENT,
  `email` varchar(255) COLLATE utf8mb4_general_ci NOT NULL,
  `purpose` varchar(24) COLLATE utf8mb4_general_ci NOT NULL,
  `code_hash` varchar(64) COLLATE utf8mb4_general_ci NOT NULL,
  `expires_at` datetime NOT NULL,
  `used_at` datetime DEFAULT NULL,
  `attempts` int NOT NULL,
  `request_ip` varchar(64) COLLATE utf8mb4_general_ci DEFAULT NULL,
  `created_at` datetime NOT NULL,
  PRIMARY KEY (`id`),
  KEY `ix_email_verifications_email_purpose_created` (`email`,`purpose`,`created_at`)
) ENGINE=InnoDB AUTO_INCREMENT=2 DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;
/*!40101 SET character_set_client = @saved_cs_client */;
/*!40101 SET @saved_cs_client     = @@character_set_client */;
/*!50503 SET character_set_client = utf8mb4 */;
CREATE TABLE `favorites` (
  `user_id` int NOT NULL,
  `torrent_id` int NOT NULL,
  `created_at` datetime NOT NULL,
  PRIMARY KEY (`user_id`,`torrent_id`),
  KEY `ix_favorites_torrent_id` (`torrent_id`),
  CONSTRAINT `favorites_ibfk_1` FOREIGN KEY (`user_id`) REFERENCES `users` (`id`) ON DELETE CASCADE,
  CONSTRAINT `favorites_ibfk_2` FOREIGN KEY (`torrent_id`) REFERENCES `torrents` (`id`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;
/*!40101 SET character_set_client = @saved_cs_client */;
/*!40101 SET @saved_cs_client     = @@character_set_client */;
/*!50503 SET character_set_client = utf8mb4 */;
CREATE TABLE `torrent_files` (
  `id` int NOT NULL AUTO_INCREMENT,
  `torrent_id` int NOT NULL,
  `file_index` int NOT NULL,
  `path` varchar(1024) COLLATE utf8mb4_general_ci NOT NULL,
  `size_bytes` bigint NOT NULL,
  `extension` varchar(24) COLLATE utf8mb4_general_ci NOT NULL,
  `is_video` tinyint(1) NOT NULL,
  PRIMARY KEY (`id`),
  UNIQUE KEY `uq_torrent_files_torrent_index` (`torrent_id`,`file_index`),
  KEY `ix_torrent_files_torrent_id` (`torrent_id`),
  CONSTRAINT `torrent_files_ibfk_1` FOREIGN KEY (`torrent_id`) REFERENCES `torrents` (`id`) ON DELETE CASCADE
) ENGINE=InnoDB AUTO_INCREMENT=63 DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;
/*!40101 SET character_set_client = @saved_cs_client */;
/*!40101 SET @saved_cs_client     = @@character_set_client */;
/*!50503 SET character_set_client = utf8mb4 */;
CREATE TABLE `torrents` (
  `id` int NOT NULL AUTO_INCREMENT,
  `info_hash` varchar(40) COLLATE utf8mb4_general_ci NOT NULL,
  `name` varchar(512) COLLATE utf8mb4_general_ci NOT NULL,
  `category` varchar(24) COLLATE utf8mb4_general_ci NOT NULL,
  `extension` varchar(24) COLLATE utf8mb4_general_ci NOT NULL,
  `size_bytes` bigint NOT NULL,
  `file_count` int NOT NULL,
  `is_video` tinyint(1) NOT NULL,
  `primary_file_index` int DEFAULT NULL,
  `raw_info` longblob,
  `torrent_blob` longblob,
  `trackers` json DEFAULT NULL,
  `source` varchar(16) COLLATE utf8mb4_general_ci NOT NULL,
  `source_ip` varchar(64) COLLATE utf8mb4_general_ci DEFAULT NULL,
  `comment` varchar(512) COLLATE utf8mb4_general_ci DEFAULT NULL,
  `created_by` varchar(128) COLLATE utf8mb4_general_ci DEFAULT NULL,
  `publisher` varchar(255) COLLATE utf8mb4_general_ci DEFAULT NULL,
  `publisher_url` varchar(512) COLLATE utf8mb4_general_ci DEFAULT NULL,
  `published_at` datetime DEFAULT NULL,
  `seeders` int NOT NULL,
  `leechers` int NOT NULL,
  `download_count` int NOT NULL,
  `view_count` int NOT NULL,
  `favorite_count` int NOT NULL,
  `requests` int NOT NULL,
  `discovered_at` datetime NOT NULL,
  `last_seen_at` datetime NOT NULL,
  `updated_at` datetime NOT NULL,
  PRIMARY KEY (`id`),
  UNIQUE KEY `ix_torrents_info_hash` (`info_hash`),
  KEY `ix_torrents_discovered_at` (`discovered_at`),
  KEY `ix_torrents_source` (`source`),
  KEY `ix_torrents_is_video` (`is_video`),
  KEY `ix_torrents_video_discovered` (`is_video`,`discovered_at`),
  KEY `ix_torrents_size` (`size_bytes`),
  KEY `ix_torrents_category_discovered` (`category`,`discovered_at`),
  KEY `ix_torrents_category` (`category`),
  KEY `ix_torrents_popularity` (`seeders`,`download_count`)
) ENGINE=InnoDB AUTO_INCREMENT=16 DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;
/*!40101 SET character_set_client = @saved_cs_client */;
/*!40101 SET @saved_cs_client     = @@character_set_client */;
/*!50503 SET character_set_client = utf8mb4 */;
CREATE TABLE `user_history` (
  `id` int NOT NULL AUTO_INCREMENT,
  `user_id` int NOT NULL,
  `torrent_id` int NOT NULL,
  `action` varchar(16) COLLATE utf8mb4_general_ci NOT NULL,
  `created_at` datetime NOT NULL,
  PRIMARY KEY (`id`),
  UNIQUE KEY `uq_user_history_user_torrent_action` (`user_id`,`torrent_id`,`action`),
  KEY `ix_user_history_user_created` (`user_id`,`created_at`),
  KEY `ix_user_history_torrent_id` (`torrent_id`),
  KEY `ix_user_history_user_id` (`user_id`),
  CONSTRAINT `user_history_ibfk_1` FOREIGN KEY (`user_id`) REFERENCES `users` (`id`) ON DELETE CASCADE,
  CONSTRAINT `user_history_ibfk_2` FOREIGN KEY (`torrent_id`) REFERENCES `torrents` (`id`) ON DELETE CASCADE
) ENGINE=InnoDB AUTO_INCREMENT=2 DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;
/*!40101 SET character_set_client = @saved_cs_client */;
/*!40101 SET @saved_cs_client     = @@character_set_client */;
/*!50503 SET character_set_client = utf8mb4 */;
CREATE TABLE `users` (
  `id` int NOT NULL AUTO_INCREMENT,
  `email` varchar(255) COLLATE utf8mb4_general_ci NOT NULL,
  `password_hash` varchar(255) COLLATE utf8mb4_general_ci NOT NULL,
  `nickname` varchar(64) COLLATE utf8mb4_general_ci NOT NULL,
  `locale` varchar(16) COLLATE utf8mb4_general_ci NOT NULL,
  `email_verified` tinyint(1) NOT NULL,
  `is_active` tinyint(1) NOT NULL,
  `created_at` datetime NOT NULL,
  `updated_at` datetime NOT NULL,
  `last_login_at` datetime DEFAULT NULL,
  PRIMARY KEY (`id`),
  UNIQUE KEY `ix_users_email` (`email`)
) ENGINE=InnoDB AUTO_INCREMENT=2 DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;
/*!40101 SET character_set_client = @saved_cs_client */;
/*!40103 SET TIME_ZONE=@OLD_TIME_ZONE */;

/*!40101 SET SQL_MODE=@OLD_SQL_MODE */;
/*!40014 SET FOREIGN_KEY_CHECKS=@OLD_FOREIGN_KEY_CHECKS */;
/*!40014 SET UNIQUE_CHECKS=@OLD_UNIQUE_CHECKS */;
/*!40111 SET SQL_NOTES=@OLD_SQL_NOTES */;

