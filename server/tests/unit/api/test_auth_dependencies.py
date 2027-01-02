"""Tests for the dependencies in app.api.dependencies.authentication."""

from unittest.mock import AsyncMock, MagicMock, patch

import pytest
from fastapi import FastAPI
from httpx import ASGITransport, AsyncClient
from sqlalchemy.exc import DBAPIError, IntegrityError, OperationalError
from sqlalchemy.exc import TimeoutError as PoolTimeoutError

from app.api.dependencies.authentication import CurrentUser, get_clerk_id, get_current_role
from app.exceptions.base import AuthorizationError, ServiceError
from app.exceptions.handlers import service_exception_handler
from app.models.enums import Role

pytestmark = pytest.mark.unit


def _make_request_with_role(role: str | None):
    """Create a mock Request with `role` in state."""
    request = MagicMock()
    request.state.role = role
    return request


class TestGetCurrentRole:
    async def test_returns_role_enum_for_valid_role(self):
        request = _make_request_with_role("admin")
        result = await get_current_role(request)
        assert result == Role.ADMIN

    async def test_raises_authorization_error_when_no_role(self):
        request = _make_request_with_role(None)
        with pytest.raises(AuthorizationError, match="No role in token"):
            await get_current_role(request)

    async def test_raises_authorization_error_for_unknown_role(self):
        request = _make_request_with_role("unknown_role")
        with pytest.raises(AuthorizationError, match="Unknown role"):
            await get_current_role(request)


async def _get_me(error: Exception) -> tuple[int, list[tuple[str, str]], list[tuple[str, str]]]:
    """Resolve the current user with `error` raised inside, over the real get_db_session.

    Returns the status, and the (method, event) pairs logged by the session and by the
    auth dependency. The method matters: only `exception` records the traceback.
    """
    app = FastAPI()
    app.state.session_factory = lambda: AsyncMock()
    app.add_exception_handler(ServiceError, service_exception_handler)
    app.dependency_overrides[get_clerk_id] = lambda: "user_abc"

    @app.get("/me")
    async def me(user: CurrentUser) -> None: ...

    with (
        patch("app.api.dependencies.authentication.user_service.resolve_user", new=AsyncMock(side_effect=error)),
        patch("app.api.dependencies.database.logger") as session_logger,
        patch("app.api.dependencies.authentication.logger") as auth_logger,
    ):
        transport = ASGITransport(app=app, raise_app_exceptions=False)
        async with AsyncClient(transport=transport, base_url="http://test") as client:
            status = (await client.get("/me")).status_code

    return (
        status,
        [(call[0], call.args[0]) for call in session_logger.method_calls],
        [(call[0], call.args[0]) for call in auth_logger.method_calls],
    )


class TestGetCurrentUserFailures:
    @pytest.mark.parametrize(
        "error,status,logged",
        [
            (OperationalError("SELECT", {}, Exception("lost")), 503, ("exception", "database_operational_error")),
            (PoolTimeoutError("pool exhausted"), 503, ("exception", "database_operational_error")),
            (IntegrityError("INSERT", {}, Exception("duplicate")), 409, ("error", "database_integrity_error")),
            (DBAPIError("SELECT", {}, Exception("driver")), 500, ("exception", "database_api_error")),
            # What asyncpg raises when the server is unreachable.
            (ConnectionRefusedError("refused"), 500, ("exception", "database_session_error")),
        ],
        ids=["lost-connection", "pool-exhausted", "integrity", "driver", "unreachable-server"],
    )
    async def test_a_database_failure_is_logged_by_the_session_and_is_not_a_401(self, error, status, logged):
        assert await _get_me(error) == (status, [logged], [])

    async def test_any_other_failure_is_a_401(self):
        assert await _get_me(RuntimeError("no email")) == (401, [], [("error", "user_provisioning_failed")])
