"""Clerk webhook endpoint.

Deliberately carries no rate limit. svix bursts on retry, and a 429 reads as
a failed delivery, provoking further retries. The signature check is the gate
and it is cheap.

There is no bearer token here either, so no signed-in user: the route writes on
behalf of Clerk.
"""

from typing import Annotated

from fastapi import (
    APIRouter,
    Depends,
)

from app.api.dependencies.database import DbSession
from app.integrations.clerk.webhooks import (
    VerifiedEvent,
    WebhookContext,
    clerk_dispatcher,
    verify_clerk_webhook,
)

router = APIRouter()


@router.post(
    "/clerk",
    status_code=204,
    operation_id="clerkWebhook",
    summary="Clerk webhook receiver",
    include_in_schema=False,
)
async def clerk_webhook(
    verified: Annotated[VerifiedEvent, Depends(verify_clerk_webhook)],
    session: DbSession,
) -> None:
    """Receive a verified Clerk webhook event and dispatch it.

    Args:
        verified: The verified event and its svix delivery id, produced by
            the signature dependency.
        session: Database session.
    """
    await clerk_dispatcher.dispatch(
        WebhookContext(
            event=verified.event,
            message_id=verified.message_id,
            session=session,
        )
    )
