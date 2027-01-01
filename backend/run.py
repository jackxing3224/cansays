#!/usr/bin/env python
"""Cansays backend launcher.

Works with standard Python installations *and* Windows embeddable/isolated Python
distributions (whose ``python*._pth`` files exclude the current directory from
``sys.path``, which makes ``python -m app...`` fail with "No module named 'app'").

Examples (run from the ``backend`` directory, or any directory):
    python run.py api --host 0.0.0.0 --port 8000
    python run.py crawler
    python run.py seed-demo
    python run.py seed-sample
    python run.py local-seeder
"""
from __future__ import annotations

import argparse
import importlib
import logging
import sys
import time
from pathlib import Path

BACKEND_DIR = Path(__file__).resolve().parent
if str(BACKEND_DIR) not in sys.path:
    sys.path.insert(0, str(BACKEND_DIR))


def _run_module_main(module_name: str, argv: list[str]) -> None:
    module = importlib.import_module(module_name)
    old_argv = sys.argv
    sys.argv = [module_name, *argv]
    try:
        module.main()
    finally:
        sys.argv = old_argv


def _cmd_api(args: argparse.Namespace) -> None:
    import uvicorn

    uvicorn.run(
        "app.main:app",
        host=args.host,
        port=args.port,
        workers=1,
        proxy_headers=True,
    )


def _cmd_crawler(_args: argparse.Namespace) -> None:
    _run_module_main("app.crawler.runner", [])


def _cmd_seed_demo(_args: argparse.Namespace) -> None:
    logging.basicConfig(level=logging.INFO, format="%(levelname)s %(message)s")
    from app.scripts.seed_demo import seed_demo_catalog

    started = time.time()
    count = seed_demo_catalog()
    print(f"Demo catalog ready: {count} new entries inserted in {time.time() - started:.2f}s")


def _cmd_seed_sample(_args: argparse.Namespace) -> None:
    from app.scripts.seed_sample import seed_sample

    result = seed_sample()
    print("Sample reel torrent ready:")
    for key, value in result.items():
        print(f"  {key}: {value}")


def _cmd_local_seeder(args: argparse.Namespace) -> None:
    argv: list[str] = []
    if args.host:
        argv += ["--host", args.host]
    if args.port:
        argv += ["--port", str(args.port)]
    _run_module_main("app.scripts.local_seeder", argv)


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(prog="run.py", description="Cansays backend launcher")
    sub = parser.add_subparsers(dest="command", required=True)

    p_api = sub.add_parser("api", help="start the FastAPI server (uvicorn)")
    p_api.add_argument("--host", default="0.0.0.0")
    p_api.add_argument("--port", type=int, default=8000)
    p_api.set_defaults(func=_cmd_api)

    p_crawler = sub.add_parser("crawler", help="run the standalone DHT crawler")
    p_crawler.set_defaults(func=_cmd_crawler)

    p_demo = sub.add_parser("seed-demo", help="insert/refresh the 14-entry demo catalog")
    p_demo.set_defaults(func=_cmd_seed_demo)

    p_sample = sub.add_parser("seed-sample", help="register the bundled demo reel torrent")
    p_sample.set_defaults(func=_cmd_seed_sample)

    p_seeder = sub.add_parser("local-seeder", help="seed the bundled demo reel for local playback")
    p_seeder.add_argument("--host", default=None, help="bind address (default: from sample_meta.json / 127.0.0.1)")
    p_seeder.add_argument("--port", type=int, default=0, help="listen port (default: 6899)")
    p_seeder.set_defaults(func=_cmd_local_seeder)
    return parser


def main() -> None:
    parser = build_parser()
    args = parser.parse_args()
    args.func(args)


if __name__ == "__main__":
    main()
