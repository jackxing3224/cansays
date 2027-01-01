"""FastAPI application entry point."""
from __future__ import annotations

import logging
from contextlib import asynccontextmanager

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from sqlalchemy import text

from app.api.router import api_router
from app.core.config import settings
from app.core.database import engine, init_db
from app.core.errors import register_exception_handlers
from app.services.stream_manager import stream_manager

logger = logging.getLogger("cansays")

API_VERSION = "1.0.0"


def _configure_logging() -> None:
    logging.basicConfig(
        level=logging.DEBUG if settings.debug else logging.INFO,
        format="%(asctime)s %(levelname)s [%(name)s] %(message)s",
    )
    for noisy in ("aiosmtplib", "asyncio", "urllib3"):
        logging.getLogger(noisy).setLevel(logging.WARNING)


@asynccontextmanager
async def lifespan(app: FastAPI):
    _configure_logging()
    logger.info("Starting %s API (env=%s)", settings.app_name, settings.app_env)
    init_db()
    if settings.seed_demo_data:
        try:
            from app.scripts.seed_demo import seed_demo_catalog

            inserted = seed_demo_catalog()
            logger.info("Demo catalog seeded (%d new items)", inserted)
        except Exception:
            logger.exception("Demo catalog seeding failed")
    if settings.crawler_enabled:
        from app.services.crawler_service import CrawlerManager

        manager = CrawlerManager()
        manager.start()
        app.state.crawler = manager
        logger.info("Embedded DHT crawler enabled")
    else:
        app.state.crawler = None
    logger.info("Streaming engine: %s", stream_manager.engine_name)
    try:
        yield
    finally:
        manager = getattr(app.state, "crawler", None)
        if manager is not None:
            manager.stop()
        stream_manager.shutdown()
        logger.info("Cansays API stopped")


app = FastAPI(
    title="Cansays API",
    description="Magnet search, DHT crawler and torrent video streaming backend for Cansays.",
    version=API_VERSION,
    docs_url="/api/docs",
    redoc_url=None,
    openapi_url="/api/openapi.json",
    lifespan=lifespan,
)

register_exception_handlers(app)

app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.cors_origin_list,
    allow_credentials=False,
    allow_methods=["*"],
    allow_headers=["*"],
    expose_headers=["Content-Range", "Accept-Ranges", "Content-Length", "Content-Disposition", "Retry-After"],
)


@app.get("/health", tags=["meta"])
@app.get(f"{settings.api_prefix}/health", tags=["meta"])
def health():
    database_ok = True
    try:
        with engine.connect() as connection:
            connection.execute(text("SELECT 1"))
    except Exception:
        database_ok = False
    return {
        "status": "ok" if database_ok else "degraded",
        "app": settings.app_name,
        "version": API_VERSION,
        "database": "ok" if database_ok else "unavailable",
        "stream_engine": stream_manager.engine_name,
        "crawler_enabled": settings.crawler_enabled,
    }


@app.get("/", include_in_schema=False)
def root():
    return {
        "name": "Cansays API",
        "version": API_VERSION,
        "docs": "/api/docs",
        "health": "/health",
    }


app.include_router(api_router, prefix=settings.api_prefix)
