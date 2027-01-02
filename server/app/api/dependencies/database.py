"""Database session dependencies for FastAPI endpoints."""

from typing import (
    Annotated,
    AsyncGenerator,
    Optional,
)

from fastapi import (
    Depends,
    Request,
)
from fastapi.exceptions import RequestValidationError
from sqlalchemy.exc import (
    DBAPIError,
    IntegrityError,
    OperationalError,
)
from sqlalchemy.exc import TimeoutError as PoolTimeoutError
from sqlalchemy.ext.asyncio import AsyncSession
from starlette.exceptions import HTTPException

from app.core.logging import logger
from app.exceptions.base import (
    DatabaseConflictError,
    DatabaseConnectionError,
    DatabaseError,
    ServiceError,
)


def _integrity_diagnostics(exc: IntegrityError) -> tuple[Optional[str], Optional[str]]:
    """Pull the constraint name and SQLSTATE out of an IntegrityError.

    The drivers hide them in different places, and only one branch is ever
    right: psycopg puts them on `orig.diag`; asyncpg does not, because
    SQLAlchemy's dialect raises its own DBAPI error carrying only pgcode
    `from` the asyncpg one, so constraint_name lives on `orig.__cause__`. This
    app runs asyncpg, so the second branch is the live one — a `.diag` lookup
    alone silently returns None here, which is what motivated the helper.

    Never widen to the driver error's `detail` or text: they carry the offending
    values ("Key (email)=(...) already exists."), which is the PII the caller is
    careful not to log.
    """
    orig = exc.orig
    diag = getattr(orig, "diag", None)
    constraint = getattr(diag, "constraint_name", None) if diag is not None else None
    if constraint is None:
        constraint = getattr(getattr(orig, "__cause__", None), "constraint_name", None)
    return constraint, getattr(orig, "sqlstate", None) or getattr(orig, "pgcode", None)


async def get_db_session(request: Request) -> AsyncGenerator[AsyncSession, None]:
    """One session and one transaction per request.

    `DbSession` uses this with `scope="function"`, so the code after `yield`
    runs once the route has returned and before the response is sent. A failed
    commit therefore still reaches the exception handlers and the client.

    The session is closed by the time a streaming body or a background task
    runs. They may read attributes that are already loaded, because the session
    factory sets `expire_on_commit=False`, but they must not use the session.
    """
    if not hasattr(request.app.state, "session_factory"):
        logger.error("session_factory_not_initialized")
        raise RuntimeError("Database session factory not initialized")

    session = request.app.state.session_factory()
    try:
        yield session
        await session.commit()
    except IntegrityError as e:
        await session.rollback()
        # logger.error(), not .exception(), against this repo's usual
        # traceback-preserving convention (server/CLAUDE.md): the traceback
        # includes asyncpg's own error, whose DETAIL line on a unique violation
        # over a PII column puts that value in the logs. The
        # constraint name is the actionable non-PII datum, and correlation_id
        # still ties the record to its request. It stays out of the raised
        # exception's context, which reaches API clients.
        constraint, sqlstate = _integrity_diagnostics(e)
        logger.error(
            "database_integrity_error",
            constraint=constraint or "unknown",
            sqlstate=sqlstate,
        )
        raise DatabaseConflictError(
            "Database constraint violation",
        ) from e
    except (DBAPIError, PoolTimeoutError) as e:
        await session.rollback()
        # asyncpg reports most lost connections as an InterfaceError, so the flag
        # SQLAlchemy sets is what tells them apart.
        if isinstance(e, (OperationalError, PoolTimeoutError)) or e.connection_invalidated:
            logger.exception("database_operational_error", error=str(e))
            raise DatabaseConnectionError(
                "Database connection or operational error",
            ) from e
        logger.exception("database_api_error", error=str(e))
        raise DatabaseError(
            "Database API error",
        ) from e
    except (ServiceError, RequestValidationError, HTTPException):
        # Each has its own exception handler, so none is a session failure.
        # HTTPException includes the rate limiter's RateLimitExceeded.
        await session.rollback()
        raise
    except Exception as e:
        # An unreachable server lands here as an OSError. It is not translated to
        # a 503, because failed calls to other services are OSErrors too.
        await session.rollback()
        logger.exception("database_session_error", error=str(e))
        raise
    finally:
        await session.close()


DbSession = Annotated[AsyncSession, Depends(get_db_session, scope="function")]
