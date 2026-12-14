import asyncio
from pathlib import Path

import httpx
import pytest
from pydantic import ValidationError

from netpulse_agent import checks, runner
from netpulse_agent.config import AgentConfig, HttpTarget, load_config

EXAMPLE = Path(__file__).parent.parent / "config.example.yaml"


def cfg(**overrides) -> AgentConfig:
    data = {
        "agent_id": "test-agent",
        "api_url": "http://api.local:8000",
        "ping": {"targets": [{"name": "router", "host": "192.168.1.1"}]},
        "dns": {
            "resolvers": [{"name": "a", "address": "1.1.1.1"}, {"name": "b", "address": "8.8.8.8"}],
            "queries": ["github.com", "example.com"],
        },
        "http": {"targets": [{"name": "site", "url": "https://example.com"}]},
    }
    data.update(overrides)
    return AgentConfig.model_validate(data)


def test_example_config_is_valid():
    c = load_config(EXAMPLE)
    assert c.agent_id == "home-mac"
    assert len(c.ping.targets) == 3


def test_env_overrides_api_url(monkeypatch):
    monkeypatch.setenv("NETPULSE_API_URL", "https://abc.execute-api.eu-central-1.amazonaws.com")
    assert "execute-api" in str(load_config(EXAMPLE).api_url)


def test_config_rejects_bad_names_and_unknown_keys():
    with pytest.raises(ValidationError):
        cfg(agent_id="has spaces")
    with pytest.raises(ValidationError):
        cfg(unknown_key=True)


def test_collect_once_runs_every_combination(monkeypatch):
    async def fake_ping(target, _cfg):
        return {
            "name": target.name,
            "target": target.host,
            "sent": 5,
            "received": 5,
            "loss_ratio": 0.0,
        }

    async def fake_dns(resolver, query, _timeout):
        return {"resolver": resolver.name, "query": query, "success": True, "duration_ms": 1.0}

    async def fake_http(_client, target, _timeout):
        return {"name": target.name, "url": str(target.url), "success": True}

    monkeypatch.setattr(checks, "ping", fake_ping)
    monkeypatch.setattr(checks, "dns_lookup", fake_dns)
    monkeypatch.setattr(checks, "http_get", fake_http)

    async def go():
        async with httpx.AsyncClient() as client:
            return await runner.collect_once(cfg(), client)

    payload = asyncio.run(go())
    assert payload["agent_id"] == "test-agent"
    assert len(payload["ping"]) == 1
    assert len(payload["dns"]) == 4  # 2 resolvers x 2 queries
    assert {(d["resolver"], d["query"]) for d in payload["dns"]} == {
        ("a", "github.com"),
        ("a", "example.com"),
        ("b", "github.com"),
        ("b", "example.com"),
    }
    assert len(payload["http"]) == 1


def test_push_sends_bearer_token_and_reports_result():
    seen = {}

    def handler(request: httpx.Request) -> httpx.Response:
        seen["url"] = str(request.url)
        seen["auth"] = request.headers.get("authorization")
        return httpx.Response(202, json={"ping": 0, "dns": 0, "http": 0})

    async def go(status_handler):
        async with httpx.AsyncClient(transport=httpx.MockTransport(status_handler)) as client:
            return await runner.push(client, cfg(), "secret-token-123456", {"x": 1})

    assert asyncio.run(go(handler)) is True
    assert seen["url"] == "http://api.local:8000/ingest/v1/metrics"
    assert seen["auth"] == "Bearer secret-token-123456"

    assert asyncio.run(go(lambda r: httpx.Response(401))) is False


def test_http_check_records_status_and_failures():
    target = HttpTarget(name="site", url="https://example.com")

    async def go(handler):
        async with httpx.AsyncClient(transport=httpx.MockTransport(handler)) as client:
            return await checks.http_get(client, target, timeout=1)

    ok = asyncio.run(go(lambda r: httpx.Response(200)))
    assert ok["success"] is True and ok["status_code"] == 200 and ok["duration_ms"] >= 0

    server_error = asyncio.run(go(lambda r: httpx.Response(503)))
    assert server_error["success"] is False and server_error["status_code"] == 503

    def boom(_r):
        raise httpx.ConnectError("no route")

    failed = asyncio.run(go(boom))
    assert failed == {
        "name": "site",
        "url": "https://example.com/",
        "success": False,
        "error": "ConnectError",
    }
