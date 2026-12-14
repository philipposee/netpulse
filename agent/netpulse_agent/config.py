"""Agent configuration: a YAML file for targets, environment variables for secrets."""

import os
from pathlib import Path
from typing import Annotated

import yaml
from pydantic import BaseModel, ConfigDict, Field, HttpUrl

Name = Annotated[str, Field(min_length=1, max_length=64, pattern=r"^[A-Za-z0-9_.\-]+$")]

TOKEN_ENV = "NETPULSE_TOKEN"  # noqa: S105 - env var name, not a secret
API_URL_ENV = "NETPULSE_API_URL"


class _Strict(BaseModel):
    model_config = ConfigDict(extra="forbid")


class PingTarget(_Strict):
    name: Name
    host: str = Field(min_length=1, max_length=255)


class PingConfig(_Strict):
    count: int = Field(default=5, ge=1, le=20)
    interval_seconds: float = Field(default=0.2, ge=0.2, le=2.0)
    timeout_seconds: float = Field(default=2.0, gt=0, le=10)
    targets: list[PingTarget] = Field(default_factory=list)


class DnsResolver(_Strict):
    name: Name
    address: str = Field(min_length=1, max_length=255)


class DnsConfig(_Strict):
    timeout_seconds: float = Field(default=3.0, gt=0, le=10)
    resolvers: list[DnsResolver] = Field(default_factory=list)
    queries: list[str] = Field(default_factory=list)


class HttpTarget(_Strict):
    name: Name
    url: HttpUrl


class HttpConfig(_Strict):
    timeout_seconds: float = Field(default=10.0, gt=0, le=30)
    targets: list[HttpTarget] = Field(default_factory=list)


class AgentConfig(_Strict):
    agent_id: Name
    api_url: HttpUrl
    interval_seconds: float = Field(default=30.0, ge=5, le=3600)
    ping: PingConfig = Field(default_factory=PingConfig)
    dns: DnsConfig = Field(default_factory=DnsConfig)
    http: HttpConfig = Field(default_factory=HttpConfig)


def load_config(path: Path) -> AgentConfig:
    """Load YAML config. NETPULSE_API_URL overrides api_url (handy after each cloud deploy)."""
    data = yaml.safe_load(path.read_text()) or {}
    if url := os.environ.get(API_URL_ENV):
        data["api_url"] = url
    return AgentConfig.model_validate(data)


def load_token() -> str:
    token = os.environ.get(TOKEN_ENV, "")
    if not token:
        raise SystemExit(f"{TOKEN_ENV} is not set. Export the same token the API uses.")
    return token
