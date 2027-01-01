"""bencode encoder/decoder used for torrent metadata, DHT and tracker responses."""
from __future__ import annotations

from typing import Any

MAX_DEPTH = 64


class BencodeError(ValueError):
    pass


def encode(value: Any) -> bytes:
    """Encode Python objects (bytes/str/int/list/tuple/dict) to bencode bytes."""
    if isinstance(value, bool):
        return b"i1e" if value else b"i0e"
    if isinstance(value, int):
        return b"i" + str(value).encode("ascii") + b"e"
    if isinstance(value, str):
        raw = value.encode("utf-8")
        return str(len(raw)).encode("ascii") + b":" + raw
    if isinstance(value, (bytes, bytearray, memoryview)):
        raw = bytes(value)
        return str(len(raw)).encode("ascii") + b":" + raw
    if isinstance(value, (list, tuple)):
        return b"l" + b"".join(encode(item) for item in value) + b"e"
    if isinstance(value, dict):
        items: list[tuple[bytes, Any]] = []
        for key, item in value.items():
            if isinstance(key, str):
                key_bytes = key.encode("utf-8")
            elif isinstance(key, (bytes, bytearray)):
                key_bytes = bytes(key)
            else:
                raise BencodeError(f"Unsupported dict key type: {type(key)!r}")
            items.append((key_bytes, item))
        items.sort(key=lambda pair: pair[0])
        return b"d" + b"".join(encode(k) + encode(v) for k, v in items) + b"e"
    raise BencodeError(f"Unsupported type for bencode: {type(value)!r}")


def _decode_at(data: bytes, index: int, depth: int) -> tuple[Any, int]:
    if depth > MAX_DEPTH:
        raise BencodeError("Maximum nesting depth exceeded")
    if index >= len(data):
        raise BencodeError("Unexpected end of data")
    char = data[index : index + 1]
    if char == b"i":
        end = data.find(b"e", index + 1)
        if end == -1:
            raise BencodeError("Unterminated integer")
        token = data[index + 1 : end]
        if not token or token in (b"-0", b"-", b"+") or (token.startswith(b"0") and len(token) > 1) or (
            token.startswith(b"-0")
        ):
            raise BencodeError("Invalid integer encoding")
        try:
            return int(token), end + 1
        except ValueError as exc:
            raise BencodeError("Invalid integer") from exc
    if char == b"l":
        result: list[Any] = []
        cursor = index + 1
        while True:
            if cursor >= len(data):
                raise BencodeError("Unterminated list")
            if data[cursor : cursor + 1] == b"e":
                return result, cursor + 1
            item, cursor = _decode_at(data, cursor, depth + 1)
            result.append(item)
    if char == b"d":
        result_dict: dict[bytes, Any] = {}
        cursor = index + 1
        while True:
            if cursor >= len(data):
                raise BencodeError("Unterminated dictionary")
            if data[cursor : cursor + 1] == b"e":
                return result_dict, cursor + 1
            key, cursor = _decode_at(data, cursor, depth + 1)
            if not isinstance(key, bytes):
                raise BencodeError("Dictionary key must be a byte string")
            value, cursor = _decode_at(data, cursor, depth + 1)
            result_dict[key] = value
    if char.isdigit():
        colon = data.find(b":", index)
        if colon == -1:
            raise BencodeError("Invalid byte string")
        length_token = data[index:colon]
        if not length_token.isdigit() or (len(length_token) > 1 and length_token.startswith(b"0")):
            raise BencodeError("Invalid byte string length")
        length = int(length_token)
        start = colon + 1
        end = start + length
        if end > len(data):
            raise BencodeError("Byte string exceeds data length")
        return data[start:end], end
    raise BencodeError(f"Unexpected token at offset {index}")


def decode(data: bytes) -> Any:
    """Decode bencode bytes. Raises BencodeError on malformed or trailing data."""
    if not isinstance(data, (bytes, bytearray, memoryview)):
        raise BencodeError("bencode input must be bytes")
    raw = bytes(data)
    if not raw:
        raise BencodeError("Empty bencode data")
    value, end = _decode_at(raw, 0, 0)
    if end != len(raw):
        raise BencodeError("Trailing data after bencode value")
    return value


def decode_prefix(data: bytes, index: int = 0) -> tuple[Any, int]:
    """Decode one value starting at index (used for framed DHT / tracker payloads)."""
    return _decode_at(bytes(data), index, 0)


def decode_dict(data: bytes) -> dict[bytes, Any]:
    value = decode(data)
    if not isinstance(value, dict):
        raise BencodeError("Expected a bencoded dictionary")
    return value
