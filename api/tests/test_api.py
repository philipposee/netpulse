import pytest
from fastapi.testclient import TestClient

from netpulse_api.main import create_app

TOKEN = "test-token-0123456789"
AUTH = {"Authorization": f"Bearer {TOKEN}"}


class FakeClock:
    def __init__(self, now: float = 1_700_000_000.0) -> None:
        self.now = now

    def __call__(self) -> float:
        return self.now


@pytest.fixture
def clock() -> FakeClock:
    return FakeClock()


@pytest.fixture
def client(clock: FakeClock) -> TestClient:
    return TestClient(create_app(api_token=TOKEN, metric_ttl_seconds=120, clock=clock))


def payload(**overrides):
    body = {
        "agent_id": "home-mac",
        "collected_at": "2026-12-11T12:00:00Z",
        "ping": [
            {
                "name": "router",
                "target": "192.168.1.1",
                "sent": 5,
                "received": 5,
                "loss_ratio": 0.0,
                "rtt_min_ms": 1.5,
                "rtt_avg_ms": 2.0,
                "rtt_max_ms": 3.0,
                "jitter_ms": 0.4,
            },
            {
                "name": "offline-nas",
                "target": "192.168.1.50",
                "sent": 5,
                "received": 0,
                "loss_ratio": 1.0,
            },
        ],
        "dns": [
            {"resolver": "cloudflare", "query": "github.com", "success": True, "duration_ms": 12.0},
            {"resolver": "router", "query": "github.com", "success": False, "error": "Timeout"},
        ],
        "http": [
            {
                "name": "github",
                "url": "https://github.com",
                "success": True,
                "status_code": 200,
                "duration_ms": 250.0,
            },
        ],
    }
    body.update(overrides)
    return body


def scrape(client: TestClient) -> str:
    resp = client.get("/metrics")
    assert resp.status_code == 200
    return resp.text


def test_healthz(client):
    assert client.get("/ingest/healthz").json() == {"status": "ok"}


@pytest.mark.parametrize("headers", [{}, {"Authorization": "Bearer wrong-token-xxxxxxxx"}])
def test_ingest_rejects_missing_or_wrong_token(client, headers):
    resp = client.post("/ingest/v1/metrics", json=payload(), headers=headers)
    assert resp.status_code == 401
    assert 'netpulse_ingest_requests_total{result="unauthorized"} 1.0' in scrape(client)


def test_ingest_accepts_and_exposes_metrics(client):
    resp = client.post("/ingest/v1/metrics", json=payload(), headers=AUTH)
    assert resp.status_code == 202
    assert resp.json() == {"ping": 2, "dns": 2, "http": 1}

    text = scrape(client)
    assert (
        'netpulse_ping_rtt_seconds{agent="home-mac",name="router",stat="avg",target="192.168.1.1"}'
        " 0.002" in text
    )
    assert 'netpulse_ping_up{agent="home-mac",name="router",target="192.168.1.1"} 1.0' in text
    assert 'netpulse_ping_up{agent="home-mac",name="offline-nas",target="192.168.1.50"} 0.0' in text
    assert 'netpulse_dns_up{agent="home-mac",query="github.com",resolver="router"} 0.0' in text
    assert (
        'netpulse_http_status_code{agent="home-mac",name="github",url="https://github.com"} 200.0'
        in text
    )
    assert 'netpulse_ingest_requests_total{result="accepted"} 1.0' in text


def test_missing_measurements_are_not_exported_as_zero(client):
    client.post("/ingest/v1/metrics", json=payload(), headers=AUTH)
    text = scrape(client)
    # The offline host has no RTT; we must not invent a 0 ms latency for it.
    assert 'name="offline-nas",stat="avg"' not in text
    # The failed DNS query has no duration either.
    assert (
        'netpulse_dns_lookup_seconds{agent="home-mac",query="github.com",resolver="router"}'
        not in text
    )


def test_series_expire_after_ttl(client, clock):
    client.post("/ingest/v1/metrics", json=payload(), headers=AUTH)
    clock.now += 119
    assert "netpulse_ping_up{" in scrape(client)

    clock.now += 2  # now 121 s after the push, past the 120 s TTL
    text = scrape(client)
    assert "netpulse_ping_up{" not in text
    assert "netpulse_agent_last_push_timestamp_seconds{" not in text


@pytest.mark.parametrize(
    "overrides",
    [
        {"agent_id": "bad agent id with spaces"},
        {"ping": [{"name": "x", "target": "1.1.1.1", "sent": 1, "received": 1, "loss_ratio": 2}]},
        {"unexpected": "field"},
        {"http": [{"name": f"site{i}", "url": "https://x", "success": True} for i in range(51)]},
    ],
)
def test_invalid_payloads_are_rejected(client, overrides):
    resp = client.post("/ingest/v1/metrics", json=payload(**overrides), headers=AUTH)
    assert resp.status_code == 422


def test_short_token_is_refused():
    with pytest.raises(ValueError):
        create_app(api_token="short")
