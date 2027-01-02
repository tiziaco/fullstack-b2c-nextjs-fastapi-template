"""Route tests over the real get_db_session, with real commits.

The shared `client` fixture replaces get_db_session with a session that is never
committed, so it cannot show whether a request's writes persist. These tests keep
the real dependency, check results from a second session, and delete their rows.
"""

import json
import uuid
from typing import NamedTuple
from unittest.mock import AsyncMock, patch

import pytest
import pytest_asyncio
from sqlalchemy import delete
from sqlmodel import select

from app.api.dependencies.agent import get_chatbot_agent
from app.api.dependencies.authentication import get_current_user
from app.api.dependencies.database import DbSession
from app.database import create_session_factory
from app.main import app
from app.models.conversation import Conversation
from app.models.user import User
from tests.integration.api.test_webhooks import post

pytestmark = pytest.mark.integration


@pytest.fixture
def session_factory(test_engine, monkeypatch):
    """The application's own session factory, over the test database."""
    factory = create_session_factory(test_engine)
    monkeypatch.setattr(app.state, "session_factory", factory, raising=False)
    return factory


class SavedUser(NamedTuple):
    """Plain values, readable whatever state the session is in."""

    id: str
    clerk_id: str
    conversation_id: str


@pytest_asyncio.fixture
async def saved_user(session_factory):
    """A committed user with one conversation, deleted after the test."""
    suffix = uuid.uuid4().hex
    saved = SavedUser(id=str(uuid.uuid4()), clerk_id=f"user_{suffix}", conversation_id=str(uuid.uuid4()))
    async with session_factory() as session:
        session.add(User(id=saved.id, clerk_id=saved.clerk_id, email=f"{suffix}@example.com", first_name="Ada"))
        await session.flush()
        session.add(Conversation(id=saved.conversation_id, user_id=saved.id, name="Private"))
        await session.commit()

    yield saved

    async with session_factory() as session:
        await session.execute(delete(Conversation).where(Conversation.user_id == saved.id))
        await session.execute(delete(User).where(User.id == saved.id))
        await session.commit()


@pytest.fixture
def signed_in(saved_user):
    """Resolve the current user from the request's own session, as the real dependency does."""

    async def current_user(session: DbSession) -> User:
        return (await session.execute(select(User).where(User.id == saved_user.id))).scalar_one()

    app.dependency_overrides[get_current_user] = current_user


@pytest.fixture
def erasure_externals(stub_checkpoint_deletion):
    """Stub Clerk and mem0; the shared fixture stubs the checkpoints."""
    with (
        patch("app.api.v1.auth.user_service.delete_user_from_clerk", new=AsyncMock()),
        patch("app.services.user.service.delete_user_memory", new=AsyncMock()),
    ):
        yield


async def _assert_erased(session_factory, user_id: str) -> None:
    async with session_factory() as session:
        user = (await session.execute(select(User).where(User.id == user_id))).scalar_one()
        conversation = (
            await session.execute(select(Conversation).where(Conversation.user_id == user_id))
        ).scalar_one()

    assert user.anonymized_at is not None
    assert user.first_name is None
    assert conversation.deleted_at is not None
    assert conversation.name == ""


class TestErasurePersists:
    """erase_user() does not commit, so each caller relies on get_db_session to do it."""

    async def test_delete_me(self, unauthenticated_client, session_factory, saved_user, signed_in, erasure_externals):
        response = await unauthenticated_client.delete("/api/v1/auth/me")

        assert response.status_code == 204
        await _assert_erased(session_factory, saved_user.id)

    async def test_user_deleted_webhook(self, unauthenticated_client, session_factory, saved_user, erasure_externals):
        response = await post(unauthenticated_client, "user.deleted", {"id": saved_user.clerk_id, "deleted": True})

        assert response.status_code == 204
        await _assert_erased(session_factory, saved_user.id)


async def test_chat_stream_reads_loaded_attributes_after_the_session_closes(
    unauthenticated_client, saved_user, signed_in, mock_agent
):
    """The stream body reads conversation.id and user.id once the session is committed and closed.

    With expire_on_commit=True those reads raise DetachedInstanceError, and the
    client gets the generator's error event instead of the reply.
    """
    received = []

    async def stream(messages, conversation_id, user_id):
        received.append((conversation_id, user_id))
        yield "Hi"

    mock_agent.get_stream_response = stream
    app.dependency_overrides[get_chatbot_agent] = lambda: mock_agent

    response = await unauthenticated_client.post(
        f"/api/v1/chatbot/chat/{saved_user.conversation_id}/stream", json={"message": "Hello"}
    )

    events = [json.loads(line.removeprefix("data: ")) for line in response.text.split("\n") if line]
    assert [event["content"] for event in events] == ["Hi", ""]
    assert received == [(saved_user.conversation_id, saved_user.id)]


async def test_chat_holds_no_connection_during_the_llm_call(
    unauthenticated_client, test_engine, saved_user, signed_in, mock_agent
):
    """An LLM call is slow: a connection held through it can die, or exhaust the pool."""
    checked_out = []
    reply = mock_agent.get_response.return_value

    async def get_response(messages, conversation_id, user_id):
        checked_out.append((test_engine.pool.checkedout(), conversation_id, user_id))
        return reply

    mock_agent.get_response = get_response
    app.dependency_overrides[get_chatbot_agent] = lambda: mock_agent

    response = await unauthenticated_client.post(
        f"/api/v1/chatbot/chat/{saved_user.conversation_id}", json={"message": "Hello"}
    )

    assert response.status_code == 200
    assert checked_out == [(0, saved_user.conversation_id, saved_user.id)]
