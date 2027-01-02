"""Tests for get_db_session's transaction boundary and its error logging."""

from typing import Any, Optional
from unittest.mock import MagicMock, patch

import pytest
from fastapi import FastAPI, HTTPException
from fastapi.exceptions import RequestValidationError
from httpx import ASGITransport, AsyncClient
from slowapi.errors import RateLimitExceeded
from sqlalchemy.exc import IntegrityError
from sqlalchemy.exc import TimeoutError as PoolTimeoutError

from app.api.dependencies.database import DbSession
from app.exceptions.base import NotFoundError, ServiceError
from app.exceptions.handlers import service_exception_handler, validation_exception_handler

pytestmark = pytest.mark.unit


class _StubSession:
    """The part of AsyncSession that get_db_session uses, recording each call."""

    def __init__(self, events: list[str], commit_error: Optional[Exception]) -> None:
        self.events = events
        self.commit_error = commit_error

    async def commit(self) -> None:
        self.events.append("commit")
        if self.commit_error is not None:
            raise self.commit_error

    async def rollback(self) -> None:
        self.events.append("rollback")

    async def close(self) -> None:
        self.events.append("close")


async def _post(
    events: list[str],
    path: str = "/items/1",
    commit_error: Optional[Exception] = None,
    route_error: Optional[Exception] = None,
) -> int:
    """POST to a small app wired like the real one, recording the first body frame in `events`."""
    app = FastAPI()
    app.state.session_factory = lambda: _StubSession(events, commit_error)
    app.add_exception_handler(ServiceError, service_exception_handler)
    app.add_exception_handler(RequestValidationError, validation_exception_handler)

    @app.post("/items/{item_id}")
    async def write(item_id: int, db_session: DbSession) -> dict[str, bool]:
        events.append("handler")
        if route_error is not None:
            raise route_error
        return {"ok": True}

    async def probed(scope: dict[str, Any], receive: Any, send: Any) -> None:
        async def probed_send(message: dict[str, Any]) -> None:
            if message["type"] == "http.response.body" and "body" not in events:
                events.append("body")
            await send(message)

        await app(scope, receive, probed_send)

    transport = ASGITransport(app=probed, raise_app_exceptions=False)
    async with AsyncClient(transport=transport, base_url="http://test") as client:
        return (await client.post(path)).status_code


class TestTransactionBoundary:
    async def test_commits_before_the_first_body_byte(self):
        events: list[str] = []

        assert await _post(events) == 200
        assert events == ["handler", "commit", "close", "body"]

    async def test_a_failing_commit_returns_409(self):
        events: list[str] = []
        conflict = IntegrityError("INSERT ...", {}, Exception("unique violation"))

        assert await _post(events, commit_error=conflict) == 409
        assert events == ["handler", "commit", "rollback", "close", "body"]

    async def test_a_route_error_rolls_back_without_committing(self):
        events: list[str] = []

        assert await _post(events, route_error=NotFoundError("gone")) == 404
        assert events == ["handler", "rollback", "close", "body"]


def _session_errors(logger: MagicMock) -> list:
    return [call for call in logger.exception.call_args_list if call.args[0] == "database_session_error"]


class TestErrorLogging:
    """database_session_error is for failures that no other handler logs."""

    @pytest.fixture
    def logger(self):
        with patch("app.api.dependencies.database.logger") as logger:
            yield logger

    async def test_a_404_is_not_logged_as_a_session_error(self, logger):
        events: list[str] = []

        assert await _post(events, route_error=NotFoundError("gone")) == 404
        assert _session_errors(logger) == []
        assert "rollback" in events

    async def test_a_422_is_not_logged_as_a_session_error(self, logger):
        events: list[str] = []

        assert await _post(events, path="/items/not-a-number") == 422
        assert _session_errors(logger) == []
        assert "rollback" in events

    async def test_a_429_is_not_logged_as_a_session_error(self, logger):
        events: list[str] = []
        exceeded = RateLimitExceeded(MagicMock(error_message=None, limit="1 per 1 minute"))

        assert await _post(events, route_error=exceeded) == 429
        assert _session_errors(logger) == []
        assert "rollback" in events

    async def test_an_http_exception_is_not_logged_as_a_session_error(self, logger):
        events: list[str] = []

        assert await _post(events, route_error=HTTPException(status_code=404)) == 404
        assert _session_errors(logger) == []
        assert "rollback" in events

    async def test_an_exhausted_pool_is_a_503_logged_as_an_operational_error(self, logger):
        events: list[str] = []

        assert await _post(events, route_error=PoolTimeoutError("pool exhausted")) == 503
        assert [call.args[0] for call in logger.exception.call_args_list] == ["database_operational_error"]
        assert "rollback" in events

    async def test_an_unexpected_exception_is_logged_with_its_traceback(self, logger):
        events: list[str] = []

        assert await _post(events, route_error=RuntimeError("boom")) == 500
        # logger.exception() is what attaches the traceback.
        assert len(_session_errors(logger)) == 1
        assert "rollback" in events
