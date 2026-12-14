"""Individual network checks. Each returns a plain dict matching the API payload schema.

Checks never raise: a failure is a measurement too (host down, DNS timeout, ...).
"""

import logging
import time

import dns.asyncresolver
import dns.exception
import httpx
from icmplib import async_ping
from icmplib.exceptions import ICMPLibError

from .config import DnsResolver, HttpTarget, PingConfig, PingTarget

log = logging.getLogger("netpulse.agent.checks")


def _ms(seconds: float) -> float:
    return round(seconds * 1000.0, 3)


async def ping(target: PingTarget, cfg: PingConfig) -> dict:
    result = {"name": target.name, "target": target.host, "sent": cfg.count}
    try:
        # privileged=False uses unprivileged ICMP sockets: works on macOS without sudo.
        host = await async_ping(
            target.host,
            count=cfg.count,
            interval=cfg.interval_seconds,
            timeout=cfg.timeout_seconds,
            privileged=False,
        )
    except ICMPLibError as exc:
        log.warning("ping %s (%s) failed: %s", target.name, target.host, exc)
        return {**result, "received": 0, "loss_ratio": 1.0}

    result.update(received=host.packets_received, loss_ratio=round(host.packet_loss, 4))
    if host.packets_received:
        result.update(
            rtt_min_ms=host.min_rtt,
            rtt_avg_ms=host.avg_rtt,
            rtt_max_ms=host.max_rtt,
            jitter_ms=host.jitter,
        )
    return result


async def dns_lookup(resolver: DnsResolver, query: str, timeout: float) -> dict:
    result = {"resolver": resolver.name, "query": query}
    r = dns.asyncresolver.Resolver(configure=False)
    r.nameservers = [resolver.address]
    r.lifetime = timeout
    start = time.perf_counter()
    try:
        await r.resolve(query, "A")
    except (dns.exception.DNSException, OSError) as exc:
        log.warning("dns %s @%s failed: %s", query, resolver.name, type(exc).__name__)
        return {**result, "success": False, "error": type(exc).__name__}
    return {**result, "success": True, "duration_ms": _ms(time.perf_counter() - start)}


async def http_get(client: httpx.AsyncClient, target: HttpTarget, timeout: float) -> dict:
    url = str(target.url)
    result = {"name": target.name, "url": url}
    start = time.perf_counter()
    try:
        resp = await client.get(url, timeout=timeout, follow_redirects=True)
    except httpx.HTTPError as exc:
        log.warning("http %s failed: %s", target.name, type(exc).__name__)
        return {**result, "success": False, "error": type(exc).__name__}
    return {
        **result,
        "success": resp.status_code < 400,
        "status_code": resp.status_code,
        "duration_ms": _ms(time.perf_counter() - start),
    }
