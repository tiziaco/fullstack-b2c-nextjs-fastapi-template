"""Integration tests for get_db_session dependency — error translation."""

import asyncio
from unittest.mock import AsyncMock, MagicMock

import pytest
from pydantic import SecretStr
from sqlalchemy import text
from sqlalchemy.engine import make_url
from sqlalchemy.exc import DBAPIError, IntegrityError, OperationalError

from app.api.dependencies.database import _integrity_diagnostics, get_db_session
from app.core.config import settings
from app.database import create_session_factory, initialize_database_engine
from app.exceptions.base import (
    DatabaseConflictError,
    DatabaseConnectionError,
    DatabaseError,
)
from app.models.user import User

pytestmark = pytest.mark.integration


def _make_mock_request():
    """Create a mock FastAPI request with session_factory on app state."""
    mock_session = AsyncMock()
    mock_session.commit = AsyncMock()
    mock_session.rollback = AsyncMock()
    mock_session.close = AsyncMock()

    mock_request = MagicMock()
    mock_request.app.state.session_factory.return_value = mock_session

    return mock_request, mock_session


class TestErrorTranslation:
    """Tests for SQLAlchemy error → domain exception mapping."""

    async def test_integrity_error_raises_database_conflict(self):
        """IntegrityError → DatabaseConflictError (409)."""
        mock_request, mock_session = _make_mock_request()
        orig_exc = Exception("unique constraint violation")
        mock_session.commit.side_effect = IntegrityError("INSERT ...", {}, orig_exc)

        gen = get_db_session(mock_request)
        await gen.__anext__()  # yields session

        with pytest.raises(DatabaseConflictError):
            await gen.athrow(IntegrityError("INSERT ...", {}, orig_exc))

    async def test_operational_error_raises_database_connection_error(self):
        """OperationalError → DatabaseConnectionError (503)."""
        mock_request, mock_session = _make_mock_request()
        orig_exc = Exception("connection refused")
        mock_session.commit.side_effect = OperationalError("SELECT ...", {}, orig_exc)

        gen = get_db_session(mock_request)
        await gen.__anext__()

        with pytest.raises(DatabaseConnectionError):
            await gen.athrow(OperationalError("SELECT ...", {}, orig_exc))

    async def test_dbapi_error_raises_database_error(self):
        """DBAPIError → DatabaseError (500)."""
        mock_request, mock_session = _make_mock_request()
        orig_exc = Exception("dbapi error")
        mock_session.commit.side_effect = DBAPIError("...", {}, orig_exc)

        gen = get_db_session(mock_request)
        await gen.__anext__()

        with pytest.raises(DatabaseError):
            await gen.athrow(DBAPIError("...", {}, orig_exc))


class TestLostConnection:
    """A connection the server closed while the request was idle.

    asyncpg reports it as an InterfaceError, not an OperationalError.
    """

    @pytest.fixture
    async def killed(self, test_engine):
        """A request whose session has lost its connection: the generator and the session."""
        request = MagicMock()
        request.app.state.session_factory = create_session_factory(test_engine)
        generator = get_db_session(request)
        session = await generator.__anext__()
        pid = (await session.execute(text("SELECT pg_backend_pid()"))).scalar_one()
        async with test_engine.connect() as other:
            await other.execute(text("SELECT pg_terminate_backend(:pid)"), {"pid": pid})
        # asyncpg learns of the closed connection from the event loop.
        raw = (await (await session.connection()).get_raw_connection()).driver_connection
        async with asyncio.timeout(5):
            while not raw.is_closed():
                await asyncio.sleep(0.01)
        return generator, session

    async def test_at_commit_is_a_503(self, killed):
        generator, _ = killed

        with pytest.raises(DatabaseConnectionError):
            await generator.__anext__()

    async def test_at_the_next_query_is_a_503(self, killed):
        generator, session = killed

        with pytest.raises(DBAPIError) as caught:
            await session.execute(text("SELECT 1"))
        with pytest.raises(DatabaseConnectionError):
            await generator.athrow(caught.value)


async def test_a_failed_write_does_not_put_its_values_in_the_error(test_engine, test_database_url, monkeypatch):
    """get_db_session logs the error text, so the values of a user row must not be in it."""
    url = make_url(test_database_url)
    for name, value in {
        "HOST": url.host,
        "PORT": url.port,
        "DB": url.database,
        "USER": url.username,
        "PASSWORD": SecretStr(url.password),
    }.items():
        monkeypatch.setattr(settings.database, name, value)

    engine = await initialize_database_engine()
    try:
        async with create_session_factory(engine)() as session:
            # PostgreSQL refuses a null byte in text.
            session.add(User(clerk_id="user_null_byte", email="ada@example.com", first_name="Ada\x00"))
            with pytest.raises(DBAPIError) as caught:
                await session.flush()
    finally:
        await engine.dispose()

    assert "ada@example.com" not in str(caught.value)


class TestIntegrityDiagnostics:
    """Tests for the constraint/SQLSTATE extraction behind the 409 log line.

    The mock-based tests above pass a bare Exception as `orig`, which is what
    let a psycopg-shaped `.diag` lookup survive on an asyncpg stack: it
    silently returned None, and the log line read `constraint=unknown` on
    every conflict. The first test here is therefore the load-bearing one —
    it provokes a genuine unique violation so the assertion runs against a
    real driver exception rather than a hand-built stand-in.
    """

    async def test_reads_the_constraint_from_a_real_asyncpg_violation(self, db_session, test_user):
        """The regression test: a real 23505 must yield a real constraint name.

        postgres_container runs with driver="asyncpg" (tests/conftest.py), so
        this reproduces production's error shape exactly. asyncpg carries the
        PG error fields on the exception SQLAlchemy's adapter chains to, not
        on `orig` itself.
        """
        duplicate = User(
            clerk_id="user_duplicate_email",
            email=test_user.email,
        )
        db_session.add(duplicate)

        with pytest.raises(IntegrityError) as caught:
            await db_session.flush()
        # A failed flush leaves the savepoint unusable for anything after it.
        await db_session.rollback()

        constraint, sqlstate = _integrity_diagnostics(caught.value)

        # Loose on the name so renaming the index (ix_user_email today) fails
        # the migration review rather than this test.
        assert constraint is not None
        assert "email" in constraint
        assert sqlstate == "23505"  # unique_violation

    def test_reads_the_constraint_from_the_psycopg_shape(self):
        """The other driver's layout, kept so a driver swap stays covered."""
        orig = MagicMock()
        orig.diag.constraint_name = "ix_user_email"
        orig.sqlstate = "23505"

        assert _integrity_diagnostics(IntegrityError("INSERT ...", {}, orig)) == (
            "ix_user_email",
            "23505",
        )

    def test_returns_none_when_the_error_carries_no_diagnostics(self):
        """Degrades to (None, None) rather than raising inside the handler."""
        assert _integrity_diagnostics(IntegrityError("INSERT ...", {}, Exception("no fields"))) == (None, None)
