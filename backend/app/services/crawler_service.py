"""Crawler orchestration: DHT node + metadata workers + heartbeat persistence."""
from __future__ import annotations

import hashlib
import ipaddress
import logging
import queue
import threading
import time
from collections import OrderedDict, deque
from datetime import datetime

from sqlalchemy import select
from sqlalchemy.exc import IntegrityError, SQLAlchemyError

from app.core.config import settings
from app.core.database import SessionLocal, init_db
from app.core.timeutil import utcnow
from app.crawler.dht import DHTNode
from app.crawler.metadata import download_metadata
from app.crawler.parser import MetadataParseError, parse_torrent_metadata
from app.models.crawl import CrawlerStat, CrawlerStatus
from app.services.ingest import store_parsed_torrent

logger = logging.getLogger("cansays.crawler")


def _is_public_ip(ip: str) -> bool:
    try:
        return ipaddress.ip_address(ip).is_global
    except ValueError:
        return False


class CrawlerManager:
    """Runs the DHT crawler and a pool of metadata download workers."""

    def __init__(self) -> None:
        self.discovery_queue: "queue.Queue[tuple[str, tuple[str, int] | None]]" = queue.Queue(
            maxsize=max(100, settings.crawler_batch_size * 500)
        )
        self._stop_event = threading.Event()
        self._lock = threading.Lock()
        self._seen: "OrderedDict[str, None]" = OrderedDict()
        self._peer_hints: "OrderedDict[str, deque[tuple[str, int]]]" = OrderedDict()
        self._counters = {
            "total_requests": 0,
            "valid_requests": 0,
            "new_hashes": 0,
            "metadata_ok": 0,
            "metadata_failed": 0,
        }
        self._last_flushed = {key: 0 for key in self._counters}
        self._workers: list[threading.Thread] = []
        self._heartbeat_thread: threading.Thread | None = None
        self._dht: DHTNode | None = None
        self._started_at: datetime | None = None
        self._bound_port = settings.crawler_bind_port
        self._running = False

    # ---------------------------------------------------------------- callbacks
    def _remember_peer_locked(self, info_hash: str, peer: tuple[str, int]) -> None:
        ip, port = peer
        if not _is_public_ip(ip) or not (0 < int(port) < 65536):
            return
        hints = self._peer_hints.get(info_hash)
        if hints is None:
            if len(self._peer_hints) >= 4000:
                self._peer_hints.popitem(last=False)
            hints = deque(maxlen=12)
            self._peer_hints[info_hash] = hints
        elif peer in hints:
            return
        hints.append((ip, int(port)))

    def on_info_hash(self, info_hash: bytes, peer: tuple[str, int] | None) -> None:
        key = info_hash.hex()
        with self._lock:
            self._counters["total_requests"] += 1
            if peer is not None:
                self._remember_peer_locked(key, peer)
            if key in self._seen:
                self._seen.move_to_end(key)
                return
            self._seen[key] = None
            while len(self._seen) > settings.crawler_seen_limit:
                self._seen.popitem(last=False)
            try:
                self.discovery_queue.put_nowait((key, peer))
            except queue.Full:
                return
            self._counters["valid_requests"] += 1
            self._counters["new_hashes"] += 1

    def on_peers(self, info_hash: bytes, peers: list[tuple[str, int]]) -> None:
        key = info_hash.hex()
        with self._lock:
            for peer in peers[:12]:
                self._remember_peer_locked(key, peer)

    def _take_peers(self, info_hash: str, hint: tuple[str, int] | None) -> list[tuple[str, int]]:
        candidates: list[tuple[str, int]] = []
        if hint is not None:
            candidates.append(hint)
        with self._lock:
            hints = self._peer_hints.get(info_hash)
            if hints:
                for peer in reversed(hints):
                    if peer not in candidates:
                        candidates.append(peer)
            self._peer_hints.pop(info_hash, None)
        return candidates[:4]

    # ------------------------------------------------------------------ workers
    def _metadata_worker(self) -> None:
        worker_name = threading.current_thread().name
        while not self._stop_event.is_set():
            try:
                info_hash, hint = self.discovery_queue.get(timeout=0.4)
            except queue.Empty:
                continue
            try:
                self._process_hash(info_hash, hint)
            except Exception:
                logger.exception("%s failed processing %s", worker_name, info_hash)
            finally:
                self.discovery_queue.task_done()

    def _process_hash(self, info_hash: str, hint: tuple[str, int] | None) -> None:
        db = SessionLocal()
        try:
            from app.services.catalog import get_torrent

            existing = get_torrent(db, info_hash)
            if existing is not None:
                existing.last_seen_at = utcnow()
                existing.requests = (existing.requests or 0) + 1
                db.commit()
                return
        except SQLAlchemyError:
            db.rollback()
            logger.exception("database lookup failed for %s", info_hash)
        finally:
            db.close()

        candidates = self._take_peers(info_hash, hint)
        if not candidates and self._dht is not None:
            # Ask the DHT thread to run an iterative get_peers lookup; peers that
            # respond are delivered through on_peers -> _peer_hints.
            self._dht.request_peer_lookup(bytes.fromhex(info_hash))
            wait_until = time.monotonic() + min(4.5, max(2.0, settings.crawler_metadata_timeout / 3.0))
            while time.monotonic() < wait_until and not self._stop_event.is_set():
                time.sleep(0.2)
                candidates = self._take_peers(info_hash, None)
                if candidates:
                    break
        if not candidates:
            with self._lock:
                self._counters["metadata_failed"] += 1
            return

        per_peer_timeout = max(4, min(10, settings.crawler_metadata_timeout))
        info_hash_bytes = bytes.fromhex(info_hash)
        metadata: bytes | None = None
        source_ip: str | None = None
        for ip, port in candidates:
            data = download_metadata(
                ip,
                port,
                info_hash_bytes,
                timeout=per_peer_timeout,
                max_size=settings.crawler_max_metadata_size,
            )
            if data and hashlib.sha1(data).hexdigest() == info_hash:
                metadata = data
                source_ip = ip
                break

        if not metadata:
            with self._lock:
                self._counters["metadata_failed"] += 1
            return

        try:
            parsed = parse_torrent_metadata(metadata, expected_info_hash=info_hash)
        except MetadataParseError as exc:
            logger.debug("invalid metadata for %s: %s", info_hash, exc)
            with self._lock:
                self._counters["metadata_failed"] += 1
            return

        db = SessionLocal()
        try:
            torrent, created = store_parsed_torrent(db, parsed, source="dht", source_ip=source_ip)
            db.commit()
            if created:
                logger.info("Crawled [%s] %s (%s, %d files)", parsed.category, parsed.name, info_hash[:12], parsed.file_count)
            with self._lock:
                self._counters["metadata_ok"] += 1
        except IntegrityError:
            db.rollback()
            with self._lock:
                self._counters["metadata_ok"] += 1
        except SQLAlchemyError:
            db.rollback()
            logger.exception("failed to store torrent %s", info_hash)
            with self._lock:
                self._counters["metadata_failed"] += 1
        finally:
            db.close()

    # ---------------------------------------------------------------- heartbeat
    def _write_status(self, *, running: bool) -> None:
        db = SessionLocal()
        try:
            row = db.get(CrawlerStatus, 1)
            if row is None:
                row = CrawlerStatus(id=1, version="1.0", bind_port=settings.crawler_bind_port)
                db.add(row)
            with self._lock:
                counters = dict(self._counters)
                new_since_flush = {
                    key: counters[key] - self._last_flushed[key] for key in self._counters
                }
                self._last_flushed.update(counters)
            now = utcnow()
            row.running = running
            row.started_at = self._started_at
            row.last_heartbeat_at = now
            row.nodes_count = self._dht.nodes_count if self._dht else 0
            row.queue_size = self.discovery_queue.qsize()
            row.metadata_pending = sum(1 for w in self._workers if w.is_alive())
            row.total_requests = counters["total_requests"]
            row.valid_requests = counters["valid_requests"]
            row.new_hashes = counters["new_hashes"]
            row.metadata_ok = counters["metadata_ok"]
            row.metadata_failed = counters["metadata_failed"]
            row.bind_port = self._bound_port
            row.updated_at = now

            if any(new_since_flush.values()):
                today = now.date()
                stat = db.scalars(select(CrawlerStat).where(CrawlerStat.date == today)).first()
                if stat is None:
                    stat = CrawlerStat(date=today)
                    db.add(stat)
                stat.total_requests = (stat.total_requests or 0) + new_since_flush["total_requests"]
                stat.valid_requests = (stat.valid_requests or 0) + new_since_flush["valid_requests"]
                stat.new_hashes = (stat.new_hashes or 0) + new_since_flush["new_hashes"]
                stat.metadata_ok = (stat.metadata_ok or 0) + new_since_flush["metadata_ok"]
                stat.metadata_failed = (stat.metadata_failed or 0) + new_since_flush["metadata_failed"]
                stat.updated_at = now
            db.commit()
        except SQLAlchemyError:
            db.rollback()
            logger.exception("failed to persist crawler heartbeat")
        finally:
            db.close()

    def _heartbeat_loop(self) -> None:
        interval = max(1, settings.crawler_status_interval)
        while not self._stop_event.wait(interval):
            self._write_status(running=True)

    # ------------------------------------------------------------- lifecycle
    def start(self) -> None:
        if self._running:
            return
        init_db()
        self._running = True
        self._stop_event.clear()
        self._started_at = utcnow()

        self._dht = DHTNode(
            bind_host=settings.crawler_bind_host,
            bind_port=settings.crawler_bind_port,
            bootstrap_nodes=settings.bootstrap_node_list,
            max_nodes=settings.crawler_max_nodes,
            on_info_hash=self.on_info_hash,
            on_peers=self.on_peers,
        )
        self._dht.start()
        time.sleep(0.15)
        self._bound_port = self._dht.bound_port

        worker_count = max(1, settings.crawler_metadata_workers)
        self._workers = []
        for index in range(worker_count):
            worker = threading.Thread(
                target=self._metadata_worker, name=f"metadata-{index + 1}", daemon=True
            )
            worker.start()
            self._workers.append(worker)

        self._heartbeat_thread = threading.Thread(
            target=self._heartbeat_loop, name="crawler-heartbeat", daemon=True
        )
        self._heartbeat_thread.start()
        self._write_status(running=True)
        logger.info(
            "Crawler started: udp=%s:%s workers=%d queue=%d",
            settings.crawler_bind_host, self._bound_port, worker_count, self.discovery_queue.maxsize,
        )

    def stop(self) -> None:
        if not self._running:
            return
        logger.info("Stopping crawler...")
        self._running = False
        self._stop_event.set()
        if self._dht is not None:
            self._dht.stop()
            self._dht.join(timeout=3.0)
        if self._heartbeat_thread is not None:
            self._heartbeat_thread.join(timeout=2.0)
        for worker in self._workers:
            worker.join(timeout=1.0)
        self._write_status(running=False)
        logger.info("Crawler stopped")

    def snapshot(self) -> dict:
        with self._lock:
            counters = dict(self._counters)
        return {
            **counters,
            "queue_size": self.discovery_queue.qsize(),
            "seen": len(self._seen),
            "nodes": self._dht.nodes_count if self._dht else 0,
            "running": self._running,
        }
