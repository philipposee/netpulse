"""Collect all checks concurrently, then push the batch to the API."""

import asyncio
import logging
from datetime import UTC, datetime

import httpx

from . import checks
from .config import AgentConfig

log = logging.getLogger("netpulse.agent")

USER_AGENT = "netpulse-agent/0.1"


async def collect_once(cfg: AgentConfig, client: httpx.AsyncClient) -> dict:
    ping_tasks = [checks.ping(t, cfg.ping) for t in cfg.ping.targets]
    dns_tasks = [
        checks.dns_lookup(r, q, cfg.dns.timeout_seconds)
        for r in cfg.dns.resolvers
        for q in cfg.dns.queries
    ]
    http_tasks = [checks.http_get(client, t, cfg.http.timeout_seconds) for t in cfg.http.targets]

    ping_res, dns_res, http_res = await asyncio.gather(
        asyncio.gather(*ping_tasks),
        asyncio.gather(*dns_tasks),
        asyncio.gather(*http_tasks),
    )
    return {
        "agent_id": cfg.agent_id,
        "collected_at": datetime.now(UTC).isoformat(),
        "ping": list(ping_res),
        "dns": list(dns_res),
        "http": list(http_res),
    }


async def push(client: httpx.AsyncClient, cfg: AgentConfig, token: str, payload: dict) -> bool:
    url = str(cfg.api_url).rstrip("/") + "/ingest/v1/metrics"
    try:
        resp = await client.post(
            url,
            json=payload,
            headers={"Authorization": f"Bearer {token}"},
            timeout=10.0,
        )
    except httpx.HTTPError as exc:
        log.error("push to %s failed: %s", url, exc)
        return False
    if resp.status_code != 202:
        log.error("push rejected: HTTP %s %s", resp.status_code, resp.text[:300])
        return False
    return True


async def run_forever(cfg: AgentConfig, token: str) -> None:
    log.info(
        "agent %s pushing to %s every %ss",
        cfg.agent_id,
        cfg.api_url,
        cfg.interval_seconds,
    )
    loop = asyncio.get_running_loop()
    async with httpx.AsyncClient(headers={"User-Agent": USER_AGENT}) as client:
        while True:
            started = loop.time()
            payload = await collect_once(cfg, client)
            if await push(client, cfg, token, payload):
                log.info(
                    "pushed ping=%d dns=%d http=%d",
                    len(payload["ping"]),
                    len(payload["dns"]),
                    len(payload["http"]),
                )
            elapsed = loop.time() - started
            await asyncio.sleep(max(0.0, cfg.interval_seconds - elapsed))
