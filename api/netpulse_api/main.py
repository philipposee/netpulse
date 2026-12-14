"""NetPulse ingestion API.

Routes:
  POST /ingest/v1/metrics   agent push (Bearer token)       -> public via API Gateway
  GET  /ingest/healthz      liveness                         -> public via API Gateway
  GET  /metrics          Prometheus scrape (no auth)      -> internal only, never routed publicly
"""

import hmac
import logging
import os
import time
from collections.abc import Callable

from fastapi import Depends, FastAPI, HTTPException, Response, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from prometheus_client import CONTENT_TYPE_LATEST, CollectorRegistry, Counter, generate_latest

from .schemas import MetricsPayload
from .store import LatestValueCollector

log = logging.getLogger("netpulse.api")

MIN_TOKEN_LENGTH = 16


def create_app(
    api_token: str,
    metric_ttl_seconds: float = 120.0,
    clock: Callable[[], float] = time.time,
) -> FastAPI:
    if len(api_token) < MIN_TOKEN_LENGTH:
        raise ValueError(f"API token must be at least {MIN_TOKEN_LENGTH} characters")

    registry = CollectorRegistry()
    store = LatestValueCollector(ttl_seconds=metric_ttl_seconds, clock=clock)
    registry.register(store)
    ingest_total = Counter(
        "netpulse_ingest_requests_total",
        "Agent push requests by result.",
        ["result"],
        registry=registry,
    )

    bearer = HTTPBearer(auto_error=False)
    expected = api_token.encode()

    def require_token(creds: HTTPAuthorizationCredentials | None = Depends(bearer)) -> None:
        if creds is None or not hmac.compare_digest(creds.credentials.encode(), expected):
            ingest_total.labels(result="unauthorized").inc()
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail="invalid or missing token",
                headers={"WWW-Authenticate": "Bearer"},
            )

    app = FastAPI(
        title="NetPulse API",
        version="0.1.0",
        docs_url="/ingest/docs",
        openapi_url="/ingest/openapi.json",
    )

    @app.get("/ingest/healthz")
    def healthz() -> dict[str, str]:
        return {"status": "ok"}

    @app.post(
        "/ingest/v1/metrics",
        status_code=status.HTTP_202_ACCEPTED,
        dependencies=[Depends(require_token)],
    )
    def ingest(payload: MetricsPayload) -> dict[str, int]:
        store.ingest(payload)
        ingest_total.labels(result="accepted").inc()
        log.info(
            "accepted push agent=%s ping=%d dns=%d http=%d",
            payload.agent_id,
            len(payload.ping),
            len(payload.dns),
            len(payload.http),
        )
        return {"ping": len(payload.ping), "dns": len(payload.dns), "http": len(payload.http)}

    @app.get("/metrics", include_in_schema=False)
    def metrics() -> Response:
        return Response(generate_latest(registry), media_type=CONTENT_TYPE_LATEST)

    return app


def create_app_from_env() -> FastAPI:
    """Entry point for uvicorn --factory. Fails fast if the token is not configured."""
    logging.basicConfig(level=os.environ.get("LOG_LEVEL", "INFO"))
    token = os.environ.get("NETPULSE_API_TOKEN", "")
    if not token:
        raise RuntimeError("NETPULSE_API_TOKEN is not set")
    ttl = float(os.environ.get("NETPULSE_METRIC_TTL_SECONDS", "120"))
    return create_app(api_token=token, metric_ttl_seconds=ttl)
