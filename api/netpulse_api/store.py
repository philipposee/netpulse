"""In-memory store of the latest measurements, exposed to Prometheus as gauges.

The agent *pushes* results; Prometheus *pulls* /metrics. To bridge the two, we keep
the latest value of every series and let Prometheus scrape it. Each series has a
TTL: if the agent stops pushing, its series disappear instead of showing a frozen
"last known value" forever (which would make a dead agent look healthy).
"""

import threading
import time
from collections.abc import Callable, Iterator

from prometheus_client.core import GaugeMetricFamily
from prometheus_client.registry import Collector

from .schemas import MetricsPayload

METRICS: dict[str, tuple[str, tuple[str, ...]]] = {
    "netpulse_ping_up": (
        "1 if the target answered at least one ping, else 0.",
        ("agent", "name", "target"),
    ),
    "netpulse_ping_rtt_seconds": (
        "Ping round-trip time; stat is min, avg or max.",
        ("agent", "name", "target", "stat"),
    ),
    "netpulse_ping_jitter_seconds": (
        "Ping jitter (mean deviation between consecutive RTTs).",
        ("agent", "name", "target"),
    ),
    "netpulse_ping_packet_loss_ratio": (
        "Fraction of ping packets lost (0..1).",
        ("agent", "name", "target"),
    ),
    "netpulse_dns_up": (
        "1 if the DNS query succeeded against this resolver, else 0.",
        ("agent", "resolver", "query"),
    ),
    "netpulse_dns_lookup_seconds": (
        "DNS resolution time.",
        ("agent", "resolver", "query"),
    ),
    "netpulse_http_up": (
        "1 if the HTTP check returned a non-error status, else 0.",
        ("agent", "name", "url"),
    ),
    "netpulse_http_duration_seconds": (
        "HTTP request duration, including redirects.",
        ("agent", "name", "url"),
    ),
    "netpulse_http_status_code": (
        "Last HTTP status code returned.",
        ("agent", "name", "url"),
    ),
    "netpulse_agent_last_push_timestamp_seconds": (
        "Unix time of the agent's last accepted push.",
        ("agent",),
    ),
}

SeriesKey = tuple[str, tuple[str, ...]]  # (metric name, label values in METRICS order)


def _ms(value: float | None) -> float | None:
    return None if value is None else value / 1000.0


class LatestValueCollector(Collector):
    def __init__(self, ttl_seconds: float, clock: Callable[[], float] = time.time) -> None:
        self._ttl = ttl_seconds
        self._clock = clock
        self._lock = threading.Lock()
        self._series: dict[SeriesKey, tuple[float, float]] = {}  # key -> (value, updated_at)

    # ---- writes ---------------------------------------------------------------

    def _set(self, metric: str, labels: dict[str, str], value: float | None, now: float) -> None:
        if value is None:
            return
        label_names = METRICS[metric][1]
        key = (metric, tuple(labels[name] for name in label_names))
        self._series[key] = (float(value), now)

    def ingest(self, payload: MetricsPayload) -> None:
        now = self._clock()
        agent = payload.agent_id
        with self._lock:
            for p in payload.ping:
                base = {"agent": agent, "name": p.name, "target": p.target}
                self._set("netpulse_ping_up", base, 1.0 if p.received > 0 else 0.0, now)
                self._set("netpulse_ping_packet_loss_ratio", base, p.loss_ratio, now)
                self._set("netpulse_ping_jitter_seconds", base, _ms(p.jitter_ms), now)
                for stat, value in (
                    ("min", p.rtt_min_ms),
                    ("avg", p.rtt_avg_ms),
                    ("max", p.rtt_max_ms),
                ):
                    self._set("netpulse_ping_rtt_seconds", {**base, "stat": stat}, _ms(value), now)

            for d in payload.dns:
                base = {"agent": agent, "resolver": d.resolver, "query": d.query}
                self._set("netpulse_dns_up", base, 1.0 if d.success else 0.0, now)
                self._set("netpulse_dns_lookup_seconds", base, _ms(d.duration_ms), now)

            for h in payload.http:
                base = {"agent": agent, "name": h.name, "url": h.url}
                self._set("netpulse_http_up", base, 1.0 if h.success else 0.0, now)
                self._set("netpulse_http_duration_seconds", base, _ms(h.duration_ms), now)
                self._set("netpulse_http_status_code", base, h.status_code, now)

            self._set("netpulse_agent_last_push_timestamp_seconds", {"agent": agent}, now, now)

    # ---- reads (called by prometheus_client on every scrape) ------------------

    def _expire(self, now: float) -> None:
        stale = [k for k, (_, ts) in self._series.items() if now - ts > self._ttl]
        for key in stale:
            del self._series[key]

    def collect(self) -> Iterator[GaugeMetricFamily]:
        now = self._clock()
        with self._lock:
            self._expire(now)
            snapshot = dict(self._series)

        families = {
            name: GaugeMetricFamily(name, help_text, labels=list(label_names))
            for name, (help_text, label_names) in METRICS.items()
        }
        for (metric, label_values), (value, _) in snapshot.items():
            families[metric].add_metric(list(label_values), value)
        yield from families.values()

    def series_count(self) -> int:
        with self._lock:
            return len(self._series)
