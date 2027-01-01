"""Application configuration loaded from environment variables / .env file."""
from __future__ import annotations

from functools import lru_cache
from pathlib import Path
from typing import Literal

from pydantic import field_validator
from pydantic_settings import BaseSettings, SettingsConfigDict

BACKEND_DIR = Path(__file__).resolve().parents[2]
PROJECT_DIR = BACKEND_DIR.parent


class Settings(BaseSettings):
    model_config = SettingsConfigDict(
        env_file=(str(BACKEND_DIR / ".env"), str(PROJECT_DIR / ".env")),
        env_file_encoding="utf-8",
        extra="ignore",
        case_sensitive=False,
    )

    # ------------------------------------------------------------------ app
    app_name: str = "Cansays"
    app_env: Literal["development", "testing", "production"] = "development"
    api_prefix: str = "/api/v1"
    debug: bool = False
    cors_origins: str = "*"

    # --------------------------------------------------------------- database
    # NOTE: the project specification names the schema "cansays".
    database_url: str = "mysql+pymysql://xiaozp:a123456@127.0.0.1:3306/cansays?charset=utf8mb4"
    db_echo: bool = False

    # ------------------------------------------------------------------- auth
    jwt_secret_key: str = "cansays-local-dev-secret-change-me-2026-9f2c1b7e"
    jwt_algorithm: str = "HS256"
    access_token_expire_minutes: int = 60 * 24 * 30  # 30 days
    verification_code_expire_minutes: int = 10
    verification_resend_seconds: int = 60
    verification_max_attempts: int = 5
    verification_hourly_limit: int = 8

    # ------------------------------------------------------------------ email
    smtp_server: str = "smtp.qq.com"
    smtp_port: int = 465
    smtp_username: str = "cansays@qq.com"
    smtp_password: str = ""
    smtp_tls: bool = True
    smtp_ssl: bool = True
    from_email: str = "cansays@qq.com"
    from_name: str = "Cansays"
    # "smtp" sends real mail; "console" logs the code (useful for local demos/tests)
    email_delivery_mode: Literal["smtp", "console"] = "smtp"
    smtp_timeout_seconds: int = 20

    # ---------------------------------------------------------------- crawler
    crawler_enabled: bool = False
    crawler_bind_host: str = "0.0.0.0"
    crawler_bind_port: int = 6881
    crawler_bootstrap_nodes: str = (
        "router.bittorrent.com:6881,router.utorrent.com:6881,"
        "dht.transmissionbt.com:6881,dht.libtorrent.org:25401"
    )
    crawler_max_nodes: int = 200
    crawler_metadata_workers: int = 10
    crawler_metadata_timeout: int = 22
    crawler_max_metadata_size: int = 8 * 1024 * 1024
    crawler_status_interval: int = 5
    crawler_batch_size: int = 8
    crawler_seen_limit: int = 200_000

    # --------------------------------------------------------------- streaming
    # auto: libtorrent on Linux when usable, native pure-python engine otherwise
    stream_engine: Literal["auto", "libtorrent", "native", "disabled"] = "auto"
    stream_listen_port: int = 6890
    stream_storage_dir: str = "storage/streams"
    stream_max_concurrent: int = 4
    stream_idle_timeout: int = 20 * 60
    stream_piece_wait_timeout: int = 45
    stream_cache_limit_mb: int = 1024
    stream_download_rate_limit: int = 0  # bytes/sec, 0 = unlimited (libtorrent)
    stream_upload_rate_limit: int = 32 * 1024  # bytes/sec (libtorrent)
    stream_max_file_size_mb: int = 16 * 1024
    stream_extra_peers: str = ""  # comma separated host:port (debug / local demo)
    stream_trackers: str = (
        "udp://tracker.opentrackr.org:1337/announce,"
        "udp://open.stealth.si:80/announce,"
        "udp://tracker.torrent.eu.org:451/announce,"
        "udp://exodus.desync.com:6969/announce,"
        "udp://tracker.openbittorrent.com:6969/announce,"
        "udp://tracker.moeking.me:6969/announce,"
        "udp://open.demonii.com:1337/announce,"
        "https://tracker.torrent.eu.org:443/announce"
    )
    stream_peer_connect_timeout: int = 8
    stream_piece_timeout: int = 25
    stream_max_peer_attempts: int = 24
    public_base_url: str = ""

    # --------------------------------------------------------------- demo data
    seed_demo_data: bool = False

    @field_validator("api_prefix")
    @classmethod
    def _strip_prefix(cls, value: str) -> str:
        return "/" + value.strip("/")

    @property
    def cors_origin_list(self) -> list[str]:
        raw = (self.cors_origins or "").strip()
        if not raw or raw == "*":
            return ["*"]
        return [origin.strip() for origin in raw.split(",") if origin.strip()]

    @property
    def stream_storage_path(self) -> Path:
        path = Path(self.stream_storage_dir)
        if not path.is_absolute():
            path = BACKEND_DIR / path
        return path

    @property
    def bootstrap_node_list(self) -> list[tuple[str, int]]:
        result: list[tuple[str, int]] = []
        for item in self.crawler_bootstrap_nodes.split(","):
            item = item.strip()
            if not item or ":" not in item:
                continue
            host, _, port = item.rpartition(":")
            try:
                result.append((host.strip(), int(port)))
            except ValueError:
                continue
        return result

    @property
    def default_tracker_list(self) -> list[str]:
        return [t.strip() for t in self.stream_trackers.split(",") if t.strip()]

    @property
    def extra_peer_list(self) -> list[tuple[str, int]]:
        peers: list[tuple[str, int]] = []
        for item in self.stream_extra_peers.split(","):
            item = item.strip()
            if not item or ":" not in item:
                continue
            host, _, port = item.rpartition(":")
            try:
                peers.append((host.strip(), int(port)))
            except ValueError:
                continue
        return peers

    @property
    def is_production(self) -> bool:
        return self.app_env == "production"


@lru_cache
def get_settings() -> Settings:
    return Settings()


settings = get_settings()
