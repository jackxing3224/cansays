"""Standalone crawler entry point: ``python -m app.crawler.runner``."""
from __future__ import annotations

import logging
import signal
import threading

from app.core.config import settings
from app.core.database import init_db
from app.services.crawler_service import CrawlerManager

logger = logging.getLogger("cansays.crawler.runner")


def main() -> None:
    logging.basicConfig(
        level=logging.DEBUG if settings.debug else logging.INFO,
        format="%(asctime)s %(levelname)s [%(name)s] %(message)s",
    )
    init_db()
    manager = CrawlerManager()
    manager.start()
    if not settings.crawler_enabled:
        logger.warning("CRAWLER_ENABLED is false but the standalone runner was started explicitly; crawling anyway")
    stop_event = threading.Event()

    def _handle_signal(signum, _frame):
        logger.info("Received signal %s", signum)
        stop_event.set()

    for sig in (signal.SIGINT, signal.SIGTERM):
        try:
            signal.signal(sig, _handle_signal)
        except (ValueError, OSError):
            pass
    try:
        while not stop_event.wait(1.0):
            pass
    finally:
        manager.stop()


if __name__ == "__main__":
    main()
