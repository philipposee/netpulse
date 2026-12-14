"""Payload contract between the local agent and the API.

String lengths and list sizes are bounded on purpose: every string becomes a
Prometheus label value, so unbounded input would mean unbounded cardinality.
"""

from datetime import datetime
from typing import Annotated

from pydantic import BaseModel, ConfigDict, Field

Name = Annotated[str, Field(min_length=1, max_length=64, pattern=r"^[A-Za-z0-9_.\-]+$")]
MAX_RESULTS = 50


class _Strict(BaseModel):
    model_config = ConfigDict(extra="forbid")


class PingResult(_Strict):
    name: Name
    target: str = Field(min_length=1, max_length=255)
    sent: int = Field(ge=0, le=1000)
    received: int = Field(ge=0, le=1000)
    loss_ratio: float = Field(ge=0.0, le=1.0)
    rtt_min_ms: float | None = Field(default=None, ge=0)
    rtt_avg_ms: float | None = Field(default=None, ge=0)
    rtt_max_ms: float | None = Field(default=None, ge=0)
    jitter_ms: float | None = Field(default=None, ge=0)


class DnsResult(_Strict):
    resolver: Name
    query: str = Field(min_length=1, max_length=253)
    success: bool
    duration_ms: float | None = Field(default=None, ge=0)
    error: str | None = Field(default=None, max_length=200)


class HttpResult(_Strict):
    name: Name
    url: str = Field(min_length=1, max_length=2048)
    success: bool
    status_code: int | None = Field(default=None, ge=100, le=599)
    duration_ms: float | None = Field(default=None, ge=0)
    error: str | None = Field(default=None, max_length=200)


class MetricsPayload(_Strict):
    agent_id: Name
    collected_at: datetime
    ping: list[PingResult] = Field(default_factory=list, max_length=MAX_RESULTS)
    dns: list[DnsResult] = Field(default_factory=list, max_length=MAX_RESULTS)
    http: list[HttpResult] = Field(default_factory=list, max_length=MAX_RESULTS)
