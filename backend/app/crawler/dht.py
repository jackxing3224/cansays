"""A lightweight Mainline DHT (BEP 5 / BEP 51) crawler node.

The node joins the public DHT, answers ``get_peers`` / ``announce_peer`` queries
with plausible replies so other nodes keep us in their routing tables, and emits
every info-hash it observes through callbacks.
"""
from __future__ import annotations

import ipaddress
import logging
import secrets
import select
import socket
import struct
import threading
import time
from collections import OrderedDict, deque
from typing import Callable, Iterable

from app.crawler.bencode import BencodeError, decode, encode

logger = logging.getLogger("cansays.crawler.dht")

K = 8
REJOIN_INTERVAL = 4.0
PENDING_TTL = 60.0

InfoHashCallback = Callable[[bytes, tuple[str, int] | None], None]
PeersCallback = Callable[[bytes, list[tuple[str, int]]], None]


def _is_global_ipv4(ip: str) -> bool:
    try:
        addr = ipaddress.IPv4Address(ip)
    except (ipaddress.AddressValueError, ValueError):
        return False
    return addr.is_global


def _xor_distance(a: bytes, b: bytes) -> int:
    return int.from_bytes(a, "big") ^ int.from_bytes(b, "big")


class DHTNode(threading.Thread):
    """Background DHT crawler node. Call :meth:`start` then :meth:`stop`."""

    def __init__(
        self,
        *,
        bind_host: str = "0.0.0.0",
        bind_port: int = 6881,
        bootstrap_nodes: Iterable[tuple[str, int]] = (),
        max_nodes: int = 200,
        on_info_hash: InfoHashCallback | None = None,
        on_peers: PeersCallback | None = None,
        query_rate: float = 20.0,
        name: str = "cansays-dht",
    ) -> None:
        super().__init__(name=name, daemon=True)
        self.bind_host = bind_host
        self.bind_port = int(bind_port)
        self.bootstrap_nodes = list(bootstrap_nodes)
        self.max_nodes = max(20, int(max_nodes))
        self.on_info_hash = on_info_hash
        self.on_peers = on_peers
        self.query_interval = 1.0 / max(1.0, float(query_rate))

        self.node_id = secrets.token_bytes(20)
        self.nodes: "OrderedDict[tuple[str, int], bytes]" = OrderedDict()
        self._nodes_lock = threading.Lock()
        self._pending: dict[bytes, tuple[str, bytes | None, float]] = {}
        self._bootstrap_cache: list[tuple[str, int]] = []
        self._bootstrap_resolved_at = 0.0
        self._stop_event = threading.Event()
        self._sock: socket.socket | None = None
        self.started_at: float | None = None
        self.bound_port: int = self.bind_port
        self.queries_sent = 0
        self.packets_received = 0
        # On-demand get_peers lookups (discovered hash -> locate peers for metadata).
        self._lookup_mutex = threading.Lock()
        self._incoming_lookups: "deque[bytes]" = deque(maxlen=1024)
        self._lookup_inflight: set[bytes] = set()
        self._lookups: dict[bytes, dict] = {}

    # ------------------------------------------------------------------ helpers
    def request_peer_lookup(self, info_hash: bytes) -> None:
        """Ask the DHT thread to run an iterative get_peers lookup for a hash."""
        if not isinstance(info_hash, bytes) or len(info_hash) != 20:
            return
        with self._lookup_mutex:
            if info_hash in self._lookup_inflight or info_hash in self._lookups:
                return
            self._lookup_inflight.add(info_hash)
            self._incoming_lookups.append(info_hash)

    def _start_lookup_round(self, info_hash: bytes, max_queries: int = 6) -> None:
        state = self._lookups.get(info_hash)
        if state is None:
            return
        if state["queries"] >= 24 or time.monotonic() - state["created"] > 10.0:
            self._finish_lookup(info_hash)
            return
        entries = self._snapshot_nodes()
        entries.sort(key=lambda item: _xor_distance(item[2], info_hash))
        sent = 0
        for ip, port, _nid in entries:
            addr = (ip, port)
            if addr in state["queried"]:
                continue
            state["queried"].add(addr)
            self.send_get_peers(addr, info_hash)
            state["queries"] += 1
            sent += 1
            if sent >= max_queries:
                break
        state["rounds"] += 1

    def _finish_lookup(self, info_hash: bytes) -> None:
        self._lookups.pop(info_hash, None)
        with self._lookup_mutex:
            self._lookup_inflight.discard(info_hash)

    def _drain_lookups(self, now: float) -> None:
        with self._lookup_mutex:
            incoming = list(self._incoming_lookups)
            self._incoming_lookups.clear()
        for info_hash in incoming:
            if info_hash in self._lookups:
                continue
            if self.nodes_count == 0:
                # Can't look anything up yet; retry on a later tick.
                with self._lookup_mutex:
                    if len(self._incoming_lookups) < 1024:
                        self._incoming_lookups.append(info_hash)
                continue
            self._lookups[info_hash] = {"created": now, "queried": set(), "queries": 0, "rounds": 0}
            self._start_lookup_round(info_hash, 8)
        for info_hash in list(self._lookups.keys()):
            if now - self._lookups[info_hash]["created"] > 10.0:
                self._finish_lookup(info_hash)

    def _neighbor(self, target: bytes) -> bytes:
        """Return a node id close to ``target`` (helps us stay in routing tables)."""
        if len(target) != 20:
            target = secrets.token_bytes(20)
        return target[:10] + self.node_id[10:]

    @property
    def nodes_count(self) -> int:
        with self._nodes_lock:
            return len(self.nodes)

    def _snapshot_nodes(self) -> list[tuple[str, int, bytes]]:
        with self._nodes_lock:
            return [(ip, port, nid) for (ip, port), nid in self.nodes.items()]

    def _add_node(self, nid: bytes, ip: str, port: int) -> None:
        if not isinstance(nid, bytes) or len(nid) != 20:
            return
        if not isinstance(port, int) or not (0 < port < 65536):
            return
        if not _is_global_ipv4(ip):
            return
        key = (ip, port)
        with self._nodes_lock:
            if key in self.nodes:
                self.nodes.move_to_end(key)
                self.nodes[key] = nid
                return
            while len(self.nodes) >= self.max_nodes:
                self.nodes.popitem(last=False)
            self.nodes[key] = nid

    def _closest_compact_nodes(self, target: bytes, count: int = K) -> bytes:
        if len(target) != 20:
            target = secrets.token_bytes(20)
        entries = self._snapshot_nodes()
        entries.sort(key=lambda item: _xor_distance(item[2], target))
        packed = bytearray()
        for ip, port, nid in entries[:count]:
            try:
                packed.extend(nid)
                packed.extend(socket.inet_aton(ip))
                packed.extend(struct.pack(">H", port))
            except OSError:
                continue
        return bytes(packed)

    def _resolve_bootstrap(self) -> None:
        now = time.monotonic()
        if self._bootstrap_cache and now - self._bootstrap_resolved_at < 120:
            return
        resolved: list[tuple[str, int]] = []
        for host, port in self.bootstrap_nodes:
            try:
                infos = socket.getaddrinfo(host, port, socket.AF_INET, socket.SOCK_DGRAM)
                for info in infos:
                    ip = info[4][0]
                    if (ip, port) not in resolved:
                        resolved.append((ip, port))
            except OSError:
                continue
        if resolved:
            self._bootstrap_cache = resolved[:16]
            self._bootstrap_resolved_at = now

    def _sendto(self, data: bytes, addr: tuple[str, int]) -> None:
        if self._sock is None:
            return
        try:
            self._sock.sendto(data, addr)
        except OSError:
            pass

    def _next_tid(self) -> bytes:
        for _ in range(32):
            tid = secrets.token_bytes(2)
            if tid not in self._pending:
                return tid
        # Extremely unlikely; clear the oldest entry.
        if self._pending:
            self._pending.pop(next(iter(self._pending)))
        return secrets.token_bytes(2)

    def _query(self, addr: tuple[str, int], method: bytes, args: dict, kind: str, info_hash: bytes | None = None) -> None:
        tid = self._next_tid()
        message = {b"t": tid, b"y": b"q", b"q": method, b"a": args}
        self._pending[tid] = (kind, info_hash, time.monotonic())
        self._sendto(encode(message), addr)
        self.queries_sent += 1

    # --------------------------------------------------------------- operations
    def send_find_node(self, addr: tuple[str, int], target_id: bytes | None = None) -> None:
        query_id = self._neighbor(target_id) if target_id else self.node_id
        args = {b"id": query_id, b"target": secrets.token_bytes(20)}
        self._query(addr, b"find_node", args, "find_node")

    def send_get_peers(self, addr: tuple[str, int], info_hash: bytes) -> None:
        args = {b"id": self._neighbor(info_hash), b"info_hash": info_hash}
        self._query(addr, b"get_peers", args, "get_peers", info_hash)

    def send_sample_infohashes(self, addr: tuple[str, int]) -> None:
        args = {b"id": self.node_id, b"target": secrets.token_bytes(20)}
        self._query(addr, b"sample_infohashes", args, "sample")

    def bootstrap(self) -> None:
        """Resolve bootstrap routers and send the first find_node queries."""
        self._resolve_bootstrap()
        for addr in self._bootstrap_cache:
            self.send_find_node(addr)

    # ------------------------------------------------------------------ parsing
    def _emit_info_hash(self, info_hash: object, peer: tuple[str, int] | None = None) -> None:
        if isinstance(info_hash, bytes) and len(info_hash) == 20 and self.on_info_hash is not None:
            try:
                self.on_info_hash(info_hash, peer)
            except Exception:  # callback errors must not kill the DHT loop
                logger.exception("on_info_hash callback failed")

    def _parse_compact_nodes(self, raw: object, *, add_to_table: bool = True) -> list[tuple[str, int, bytes]]:
        if not isinstance(raw, bytes) or len(raw) % 26 != 0:
            return []
        result: list[tuple[str, int, bytes]] = []
        for offset in range(0, min(len(raw), 26 * 32), 26):
            nid = raw[offset : offset + 20]
            ip = socket.inet_ntoa(raw[offset + 20 : offset + 24])
            (port,) = struct.unpack(">H", raw[offset + 24 : offset + 26])
            result.append((ip, port, nid))
            if add_to_table:
                self._add_node(nid, ip, port)
        return result

    def _handle_query(self, msg: dict, addr: tuple[str, int]) -> None:
        method = msg.get(b"q")
        args = msg.get(b"a")
        tid = msg.get(b"t")
        if not isinstance(method, bytes) or not isinstance(args, dict) or not isinstance(tid, bytes):
            return
        sender_id = args.get(b"id")
        if isinstance(sender_id, bytes) and len(sender_id) == 20:
            self._add_node(sender_id, addr[0], addr[1])

        def reply(result: dict) -> None:
            self._sendto(encode({b"t": tid, b"y": b"r", b"r": result}), addr)

        if method == b"ping":
            reply({b"id": self._neighbor(sender_id if isinstance(sender_id, bytes) else self.node_id)})
        elif method == b"find_node":
            target = args.get(b"target")
            if not isinstance(target, bytes) or len(target) != 20:
                target = secrets.token_bytes(20)
            reply({b"id": self._neighbor(target), b"nodes": self._closest_compact_nodes(target)})
        elif method == b"get_peers":
            info_hash = args.get(b"info_hash")
            if not isinstance(info_hash, bytes) or len(info_hash) != 20:
                self._send_error(tid, 203, b"bad info_hash", addr)
                return
            token = info_hash[:2]
            reply(
                {
                    b"id": self._neighbor(info_hash),
                    b"token": token,
                    b"nodes": self._closest_compact_nodes(info_hash),
                }
            )
            self._emit_info_hash(info_hash, None)
        elif method == b"announce_peer":
            info_hash = args.get(b"info_hash")
            if not isinstance(info_hash, bytes) or len(info_hash) != 20:
                self._send_error(tid, 203, b"bad info_hash", addr)
                return
            token = args.get(b"token")
            port = args.get(b"port")
            implied = args.get(b"implied_port")
            peer_port = int(port) if isinstance(port, int) and 0 < port < 65536 else addr[1]
            if implied not in (None, 0):
                peer_port = addr[1]
            # Legacy nodes use info_hash[:2] as token which matches what we issue.
            token_ok = isinstance(token, bytes) and token[:2] == info_hash[:2]
            reply({b"id": self._neighbor(sender_id if isinstance(sender_id, bytes) else self.node_id)})
            peer = (addr[0], peer_port) if token_ok else None
            self._emit_info_hash(info_hash, peer)
        elif method == b"sample_infohashes":
            target = args.get(b"target")
            if not isinstance(target, bytes) or len(target) != 20:
                target = secrets.token_bytes(20)
            nodes = self._closest_compact_nodes(target)
            reply(
                {
                    b"id": self._neighbor(target),
                    b"interval": 300,
                    b"num": len(nodes) // 26,
                    b"samples": b"",
                    b"nodes": nodes,
                }
            )
        else:
            self._send_error(tid, 204, b"Method Unknown", addr)

    def _send_error(self, tid: bytes, code: int, text: bytes, addr: tuple[str, int]) -> None:
        self._sendto(encode({b"t": tid, b"y": b"e", b"e": [code, text]}), addr)

    def _handle_response(self, msg: dict, addr: tuple[str, int]) -> None:
        tid = msg.get(b"t")
        result = msg.get(b"r")
        if not isinstance(tid, bytes) or not isinstance(result, dict):
            return
        pending = self._pending.pop(tid, None)
        if pending is None:
            return
        kind, info_hash, _ = pending
        responder_id = result.get(b"id")
        if isinstance(responder_id, bytes) and len(responder_id) == 20:
            self._add_node(responder_id, addr[0], addr[1])

        if kind == "find_node":
            self._parse_compact_nodes(result.get(b"nodes"))
            return

        if kind == "get_peers" and info_hash is not None:
            values = result.get(b"values")
            peers: list[tuple[str, int]] = []
            if isinstance(values, list):
                for item in values[:100]:
                    if isinstance(item, bytes) and len(item) == 6:
                        ip = socket.inet_ntoa(item[:4])
                        (port,) = struct.unpack(">H", item[4:6])
                        if _is_global_ipv4(ip) and 0 < port < 65536:
                            peers.append((ip, port))
            nodes = self._parse_compact_nodes(result.get(b"nodes"))
            lookup = self._lookups.get(info_hash)
            if peers:
                if self.on_peers is not None:
                    try:
                        self.on_peers(info_hash, peers)
                    except Exception:
                        logger.exception("on_peers callback failed")
                if lookup is not None:
                    self._finish_lookup(info_hash)
            elif lookup is not None:
                # Keep walking towards the target with the nodes we just learned.
                if (nodes or lookup["queries"] < 8) and time.monotonic() - lookup["created"] < 8.0:
                    self._start_lookup_round(info_hash, 4)
            else:
                self._emit_info_hash(info_hash, None)
            return

        if kind == "sample":
            samples = result.get(b"samples")
            if isinstance(samples, bytes):
                for offset in range(0, len(samples) - (len(samples) % 20), 20):
                    self._emit_info_hash(samples[offset : offset + 20], None)
            self._parse_compact_nodes(result.get(b"nodes"))

    def _handle_packet(self, data: bytes, addr: tuple[str, int]) -> None:
        self.packets_received += 1
        try:
            msg = decode(data)
        except BencodeError:
            return
        if not isinstance(msg, dict):
            return
        kind = msg.get(b"y")
        try:
            if kind == b"q":
                self._handle_query(msg, addr)
            elif kind == b"r":
                self._handle_response(msg, addr)
        except Exception:  # malformed packet: never stop crawling
            logger.debug("failed to handle DHT packet from %s", addr, exc_info=True)

    # --------------------------------------------------------------------- loop
    def _maintenance(self, now: float) -> None:
        # Drop stale pending transactions.
        if self._pending:
            stale = [tid for tid, item in self._pending.items() if now - item[2] > PENDING_TTL]
            for tid in stale:
                self._pending.pop(tid, None)
        self._drain_lookups(now)
        if self.nodes_count < K:
            if not hasattr(self, "_last_rejoin") or now - getattr(self, "_last_rejoin", 0.0) > REJOIN_INTERVAL:
                self._last_rejoin = now
                self.bootstrap()

    def _crawl_once(self) -> None:
        nodes = self._snapshot_nodes()
        if not nodes:
            self._resolve_bootstrap()
            if self._bootstrap_cache:
                self.send_find_node(secrets.choice(self._bootstrap_cache))
            return
        ip, port, _nid = secrets.choice(nodes)
        addr = (ip, port)
        roll = secrets.randbelow(100)
        if roll < 8:
            self.send_sample_infohashes(addr)
        else:
            self.send_find_node(addr)

    def run(self) -> None:  # noqa: D401 - thread entry
        sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        try:
            sock.bind((self.bind_host, self.bind_port))
        except OSError as exc:
            logger.error("DHT node could not bind %s:%s: %s", self.bind_host, self.bind_port, exc)
            try:
                sock.close()
            except OSError:
                pass
            self._stop_event.set()
            return
        sock.setblocking(False)
        self._sock = sock
        try:
            self.bound_port = sock.getsockname()[1]
        except OSError:
            self.bound_port = self.bind_port
        self.started_at = time.time()
        logger.info("DHT node listening on UDP %s:%s (id=%s)", self.bind_host, self.bound_port, self.node_id.hex()[:8])

        next_query_at = 0.0
        next_maintenance_at = 0.0
        try:
            self.bootstrap()
            while not self._stop_event.is_set():
                now = time.monotonic()
                if now >= next_query_at:
                    self._crawl_once()
                    next_query_at = now + self.query_interval
                if now >= next_maintenance_at:
                    self._maintenance(now)
                    next_maintenance_at = now + 1.0
                try:
                    readable, _, _ = select.select([sock], [], [], 0.02)
                except (OSError, ValueError):
                    break
                if not readable:
                    continue
                for _ in range(64):
                    try:
                        data, addr = sock.recvfrom(65535)
                    except (BlockingIOError, InterruptedError):
                        break
                    except OSError:
                        break
                    self._handle_packet(data, addr)
        finally:
            try:
                sock.close()
            except OSError:
                pass
            self._sock = None
            logger.info("DHT node stopped")

    def stop(self) -> None:
        self._stop_event.set()
