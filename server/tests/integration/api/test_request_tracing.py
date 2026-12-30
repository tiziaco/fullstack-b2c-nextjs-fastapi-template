"""Ordinary HTTP requests must not be exported to Langfuse.

Langfuse registers a global OpenTelemetry tracer provider, and FastAPI traces
every request as soon as one exists. Left on, each request, health checks
included, is shipped to Langfuse beside the LLM traces it is there for.
"""

import pytest
from httpx import AsyncClient
from opentelemetry import trace
from opentelemetry.sdk.trace import TracerProvider
from opentelemetry.sdk.trace.export import SimpleSpanProcessor
from opentelemetry.sdk.trace.export.in_memory_span_exporter import InMemorySpanExporter

pytestmark = pytest.mark.integration


async def test_a_request_creates_no_spans(client: AsyncClient) -> None:
    provider = trace.get_tracer_provider()
    assert isinstance(provider, TracerProvider), "Langfuse should have registered a real provider"
    exporter = InMemorySpanExporter()
    processor = SimpleSpanProcessor(exporter)
    provider.add_span_processor(processor)
    try:
        response = await client.get("/")
    finally:
        processor.shutdown()

    assert response.status_code == 200
    assert [span.name for span in exporter.get_finished_spans()] == []
