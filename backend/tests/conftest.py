"""Pytest bootstrap: isolated SQLite database, console email, native streaming."""
from __future__ import annotations

import os
import shutil
import tempfile
from pathlib import Path

_TEST_ROOT = Path(tempfile.mkdtemp(prefix="cansays-tests-"))
os.environ["DATABASE_URL"] = f"sqlite:///{(_TEST_ROOT / 'test.db').as_posix()}"
os.environ["APP_ENV"] = "testing"
os.environ["CRAWLER_ENABLED"] = "false"
os.environ["EMAIL_DELIVERY_MODE"] = "console"
os.environ["STREAM_ENGINE"] = "native"
os.environ["STREAM_STORAGE_DIR"] = str(_TEST_ROOT / "streams")
os.environ["SEED_DEMO_DATA"] = "false"
os.environ["JWT_SECRET_KEY"] = "unit-test-secret-key-0123456789abcdef0123456789abcdef"
os.environ["VERIFICATION_RESEND_SECONDS"] = "60"
os.environ["STREAM_PIECE_WAIT_TIMEOUT"] = "20"

import pytest  # noqa: E402
from fastapi.testclient import TestClient  # noqa: E402

from app.core.database import Base, engine  # noqa: E402
from app.main import app  # noqa: E402
from app.services.stream_manager import stream_manager  # noqa: E402


@pytest.fixture(autouse=True)
def clean_database():
    Base.metadata.drop_all(bind=engine)
    Base.metadata.create_all(bind=engine)
    stream_manager.shutdown()
    yield
    stream_manager.shutdown()


@pytest.fixture()
def client():
    with TestClient(app) as test_client:
        yield test_client


def pytest_sessionfinish(session, exitstatus):  # noqa: ARG001
    stream_manager.shutdown()
    shutil.rmtree(_TEST_ROOT, ignore_errors=True)
