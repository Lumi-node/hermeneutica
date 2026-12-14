"""Shared fixtures for the API tests.

The tests run the FastAPI app in process with a fake connection pool, so they
need no database. Run them from the repository root:

    pip install -r web/api/requirements.txt pytest
    python -m pytest tests
"""

import sys
from pathlib import Path

import pytest

REPO_ROOT = Path(__file__).resolve().parent.parent
if str(REPO_ROOT) not in sys.path:
    sys.path.insert(0, str(REPO_ROOT))


class FakePool:
    """Stands in for an asyncpg pool.

    `routes` is a list of (sql_fragment, rows). A query gets the rows of the
    first entry whose fragment appears in its SQL text, with runs of
    whitespace in both treated as one space; `fetchrow` returns the first of
    those rows or None. Every call is recorded in `calls`.
    """

    def __init__(self, routes):
        self.routes = routes
        self.calls = []

    def _rows(self, query, args):
        self.calls.append((query, args))
        flat = " ".join(query.split())
        for fragment, rows in self.routes:
            if " ".join(fragment.split()) in flat:
                return rows(args) if callable(rows) else rows
        raise AssertionError(f"FakePool has no rows for query:\n{query}")

    async def fetch(self, query, *args):
        return list(self._rows(query, args))

    async def fetchrow(self, query, *args):
        rows = self._rows(query, args)
        return rows[0] if rows else None

    async def fetchval(self, query, *args):
        row = await self.fetchrow(query, *args)
        return None if row is None else next(iter(row.values()))

    def acquire(self):
        pool = self

        class _Conn:
            async def __aenter__(self):
                return pool

            async def __aexit__(self, *exc):
                return False

        return _Conn()


@pytest.fixture
def make_client(monkeypatch):
    """Return a factory: make_client(routes) -> (TestClient, FakePool).

    The client is not entered as a context manager, so the app's lifespan
    (which would connect to PostgreSQL) does not run.
    """
    from fastapi.testclient import TestClient

    from web.api import db
    from web.api.main import app

    def _make(routes):
        pool = FakePool(routes)
        monkeypatch.setattr(db, "pool", pool)
        return TestClient(app, raise_server_exceptions=False), pool

    return _make
