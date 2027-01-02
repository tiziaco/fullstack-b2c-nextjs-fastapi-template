"""Tests for get_db_session's transaction boundary."""

from typing import Any, Optional

import pytest
from fastapi import FastAPI
from httpx import ASGITransport, AsyncClient
from sqlalchemy.exc import IntegrityError

from app.api.dependencies.database import DbSession
from app.exceptions.base import NotFoundError, ServiceError
from app.exceptions.handlers import service_exception_handler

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
