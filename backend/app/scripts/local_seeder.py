"""Run the local demo-reel seeder: ``python -m app.scripts.local_seeder``.

Pair it with ``STREAM_EXTRA_PEERS=127.0.0.1:6899`` to try video playback locally
without relying on public swarm peers.
"""
from __future__ import annotations

import argparse
import json
import logging
import signal
import threading
from pathlib import Path

from app.core.config import BACKEND_DIR
from app.scripts.simple_seeder import SimpleSeeder

ASSET_DIR = BACKEND_DIR / "demo_assets"


def main() -> None:
    parser = argparse.ArgumentParser(description="Cansays local demo seeder")
    parser.add_argument("--port", type=int, default=0, help="listen port (default: from sample_meta.json)")
    parser.add_argument("--host", default="127.0.0.1")
    args = parser.parse_args()
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")

    meta_path = ASSET_DIR / "sample_meta.json"
    if not meta_path.is_file():
        raise SystemExit("sample_meta.json not found. Run `python -m app.scripts.seed_sample` first.")
    meta = json.loads(meta_path.read_text(encoding="utf-8"))
    seeder = SimpleSeeder(
        ASSET_DIR / meta["file_name"],
        int(meta["piece_length"]),
        meta["info_hash"],
        host=args.host,
        port=args.port or int(meta["seeder_port"]),
    )
    seeder.start()
    print(
        f"Seeding {meta['name']} ({meta['file_size']} bytes, {meta['piece_count']} pieces)\n"
        f"info_hash: {meta['info_hash']}\n"
        f"peer: {args.host}:{seeder.port}\n"
        f"Make sure the backend uses STREAM_EXTRA_PEERS={args.host}:{seeder.port}"
    )
    stop = threading.Event()

    def _handle(signum, _frame):
        logging.info("Stopping seeder (signal %s)", signum)
        stop.set()

    for sig in (signal.SIGINT, signal.SIGTERM):
        try:
            signal.signal(sig, _handle)
        except (ValueError, OSError):
            pass
    try:
        while not stop.wait(0.5):
            pass
    finally:
        seeder.stop()


if __name__ == "__main__":
    main()
