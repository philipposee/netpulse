# ADR-002: Bridging the agent's push model to Prometheus' pull model

- **Status:** Accepted
- **Date:** 2026-12-11

## Context

The agent sits behind home NAT, so it must **push** results outbound over HTTPS.
Prometheus **pulls** (scrapes) metrics from targets it can reach. It cannot reach the agent.
Something in the cloud has to sit between the two.

## Options considered

1. **FastAPI keeps the latest values in memory and exposes `/metrics`**, which Prometheus scrapes.
2. **FastAPI forwards to Prometheus' remote-write receiver** (`--web.enable-remote-write-receiver`). This keeps the agent's original timestamps.
3. **Prometheus Pushgateway.** The agent or API pushes to it, and Prometheus scrapes it.

## Decision

Option 1, with a **per-series TTL** (default 120 s).

- The API validates and authenticates the push, then stores `value + last_updated` per series.
- On every scrape, series older than the TTL are dropped.
- The agent pushes every 30 s and Prometheus scrapes every 15 s, so no data point is missed.

## Why not the others

- **Remote write** needs snappy-compressed protobuf and more code in the API. Its main benefit is exact sample timestamps, which don't matter at a 30 s resolution. It can be revisited if we want buffering or backfill.
- **Pushgateway** never expires series. A dead agent would look healthy forever ("last known value"), and it adds one more container.

## Consequences

- ➕ Simple, and fully unit-tested, including expiry with a fake clock.
- ➕ A stopped agent shows up as **"no data" / "agent offline"**, not as stale green values.
- ➕ Missing measurements (e.g. RTT for a host that didn't answer) are **not** exported as 0. Exporting them as 0 would fake perfect latency.
- ➖ Sample timestamp = scrape time, not measurement time (up to ~15 s skew).
- ➖ State is in-memory and single-instance. That's fine for one task with a single replica.
- Label cardinality is bounded by schema limits: max 50 results per type, and name/URL length limits.
