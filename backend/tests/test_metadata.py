from __future__ import annotations

import hashlib
import socket
import struct
import time

import pytest

from app.crawler.bencode import BencodeError, decode, encode
from app.crawler.dht import DHTNode
from app.crawler.metadata import download_metadata
from app.crawler.parser import MetadataParseError, parse_torrent_metadata
from tests.helpers import FakeMetadataPeer, build_torrent_metadata


def test_bencode_roundtrip_and_errors():
    value = {b"a": [1, b"two", {b"nested": b"ok"}], b"b": b"\x00\xff"}
    assert decode(encode(value)) == value
    assert encode({b"b": 1, b"a": 2}) == b"d1:ai2e1:bi1ee"
    assert encode("中文") == b"6:\xe4\xb8\xad\xe6\x96\x87"
    for malformed in (b"", b"i12", b"d1:ai1e", b"l1:a", b"i01e", b"5:abc", b"d1:a1:bejunk"):
        with pytest.raises(BencodeError):
            decode(malformed)


def test_parser_multi_file_video_classification():
    torrent_bytes, raw_info, _ = build_torrent_metadata(
        "Open Movie Pack",
        [
            ("Movie/feature.mp4", 4_000_000),
            ("Movie/feature.srt", 2_000),
            ("Extras/cover.jpg", 300_000),
        ],
        piece_length=262144,
        comment="A test movie",
    )
    parsed = parse_torrent_metadata(torrent_bytes)
    assert parsed.info_hash == hashlib.sha1(raw_info).hexdigest()
    assert parsed.name == "Open Movie Pack"
    assert parsed.category == "video"
    assert parsed.is_video is True
    assert parsed.primary_file_index == 0
    assert parsed.file_count == 3
    assert parsed.size_bytes == 4_302_000
    assert parsed.extension == "mp4"
    assert parsed.comment == "A test movie"
    assert parsed.created_by == "pytest"
    assert parsed.piece_length == 262144
    assert len(parsed.piece_hashes) == 20 * ((parsed.size_bytes + 262143) // 262144)
    assert [f["path"] for f in parsed.files] == ["Movie/feature.mp4", "Movie/feature.srt", "Extras/cover.jpg"]
    assert parsed.trackers[0] == "udp://tracker.example.com:1337/announce"
    assert len(parsed.trackers) > 1  # default public trackers merged

    with pytest.raises(MetadataParseError):
        parse_torrent_metadata(torrent_bytes, expected_info_hash="0" * 40)
    with pytest.raises(MetadataParseError):
        parse_torrent_metadata(b"not-bencode")


def test_parser_single_file_audio_and_unicode():
    _, raw_info, _ = build_torrent_metadata("夜曲.flac", [("夜曲.flac", 900_000)], piece_length=262144)
    parsed = parse_torrent_metadata(raw_info)
    assert parsed.name == "夜曲.flac"
    assert parsed.category == "audio"
    assert parsed.is_video is False
    assert parsed.primary_file_index is None
    assert parsed.file_count == 1
    assert parsed.size_bytes == 900_000


def test_dht_node_handles_queries_and_responses():
    observed: list[tuple[bytes, tuple | None]] = []
    node = DHTNode(bootstrap_nodes=[], on_info_hash=lambda ih, peer: observed.append((ih, peer)))
    sent: list[tuple[bytes, tuple]] = []
    node._sendto = lambda data, addr: sent.append((data, addr))  # type: ignore[method-assign]

    info_hash = bytes(range(20))
    peer_id = b"p" * 20
    get_peers = encode(
        {b"t": b"aa", b"y": b"q", b"q": b"get_peers", b"a": {b"id": peer_id, b"info_hash": info_hash}}
    )
    node._handle_packet(get_peers, ("8.8.8.8", 6881))
    assert observed and observed[-1] == (info_hash, None)
    response = decode(sent[-1][0])
    assert response[b"y"] == b"r" and response[b"t"] == b"aa"
    assert response[b"r"][b"token"] == info_hash[:2]
    assert len(response[b"r"][b"id"]) == 20

    announce = encode(
        {
            b"t": b"ab",
            b"y": b"q",
            b"q": b"announce_peer",
            b"a": {
                b"id": peer_id,
                b"info_hash": info_hash,
                b"token": info_hash[:2],
                b"port": 51413,
                b"implied_port": 0,
            },
        }
    )
    node._handle_packet(announce, ("8.8.4.4", 6881))
    assert observed[-1] == (info_hash, ("8.8.4.4", 51413))

    # A forged token is still counted as an observed hash but not trusted as a peer hint.
    forged = encode(
        {
            b"t": b"ac",
            b"y": b"q",
            b"q": b"announce_peer",
            b"a": {b"id": peer_id, b"info_hash": info_hash, b"token": b"zz", b"port": 1234},
        }
    )
    node._handle_packet(forged, ("8.8.4.4", 6881))
    assert observed[-1] == (info_hash, None)

    # find_node response adds a global node to the routing table.
    nid = b"n" * 20
    compact = nid + socket.inet_aton("9.9.9.9") + struct.pack(">H", 6881)
    node._pending[b"zz"] = ("find_node", None, time.monotonic())
    node._handle_packet(
        encode({b"t": b"zz", b"y": b"r", b"r": {b"id": b"r" * 20, b"nodes": compact}}),
        ("9.9.9.9", 6881),
    )
    # get_peers sender (8.8.8.8), announce sender (8.8.4.4) and the responder
    # (which shares ip:port with the node in the compact blob) are now known.
    assert node.nodes_count == 3

    # sample_infohashes reply emits every 20-byte hash.
    node._pending[b"ss"] = ("sample", None, time.monotonic())
    samples = bytes(range(20)) + bytes(range(20, 40))
    node._handle_packet(
        encode({b"t": b"ss", b"y": b"r", b"r": {b"id": b"r" * 20, b"samples": samples}}),
        ("9.9.9.9", 6881),
    )
    assert observed[-1][0] == bytes(range(20, 40))


def test_bep9_metadata_download_from_fake_peer():
    # Large synthetic piece table makes the info dictionary span multiple 16 KiB metadata pieces.
    torrent_bytes, raw_info, _ = build_torrent_metadata(
        "Huge Archive",
        [(f"part{i}.bin", 700_000_000) for i in range(2)],
        piece_length=16384,
    )
    assert len(raw_info) > 16384 * 2
    info_hash = bytes.fromhex(hashlib.sha1(raw_info).hexdigest())
    peer = FakeMetadataPeer(info_hash, raw_info)
    peer.start()
    try:
        metadata = download_metadata(
            "127.0.0.1", peer.port, info_hash, timeout=8, max_size=4 * 1024 * 1024, allow_private=True
        )
        assert metadata == raw_info
        assert peer.sent_pieces >= 2
        # Private peers are refused unless explicitly allowed (SSRF guard).
        assert download_metadata("127.0.0.1", peer.port, info_hash, timeout=2) is None
        # Wrong info hash never returns metadata.
        assert (
            download_metadata(
                "127.0.0.1", peer.port, b"\x01" * 20, timeout=2, allow_private=True
            )
            is None
        )
    finally:
        peer.stop()
