# ADR-001: API Gateway HTTP API for ingress (instead of ALB or Cloudflare Tunnel)

- **Status:** Accepted
- **Date:** 2026-12-11

## Context

The ECS Fargate task (FastAPI + Prometheus + Grafana) must be reachable by:

- the local agent, which pushes metrics over HTTPS, and
- a browser, to open Grafana.

Constraints:

- **No custom domain.** We will not buy one.
- **Valid TLS.** Agent tokens and Grafana credentials must not travel in clear text.
- **Stable endpoint.** The agent should not need reconfiguring after every deploy.
- **Near-zero idle cost.** The app layer is destroyed after each session.
- **Minimal exposure.** The task should not accept traffic directly from the internet.

Fargate tasks get a new public IP on every deploy, so a bare task IP satisfies none of these.

## Options considered

| | API Gateway HTTP API | ALB + self-signed cert | Cloudflare quick tunnel |
|---|---|---|---|
| Works without a domain | ✅ | ⚠️ browser warning | ⚠️ random URL |
| Stable URL across deploys | ✅ (kept in the persistent layer) | ❌ ALB DNS name changes | ❌ changes every start |
| Valid HTTPS in the browser | ✅ | ❌ | ✅ |
| Inbound exposure | API Gateway only | ALB :443 | none |
| Cost for about 20 h/month | ~$0–0.50 | ~$0.80 (~$18/mo if kept running) | $0 |
| Extra deploy time | none | +2–3 min | none |
| Terraform complexity | high | medium | low |

With a domain, **ALB + ACM** or a **Cloudflare named tunnel** would both be strong choices.

## Decision

Use an **API Gateway HTTP API** with a **VPC Link** to the ECS service, discovered via **AWS Cloud Map**.

The API Gateway, VPC Link, Cloud Map namespace and the VPC live in the **persistent `base` layer**, because they are free or billed per request. Only the ECS resources in the **`app` layer** are created and destroyed per session.

## Consequences

- ➕ Valid TLS and a stable `https://<id>.execute-api.eu-central-1.amazonaws.com` URL, with no domain.
- ➕ The task's security group accepts traffic only from the VPC Link security group.
- ➕ Infrastructure is split by lifecycle (bootstrap / base / app). This is a realistic pattern.
- ➖ HTTP APIs don't support WebSockets, so Grafana Live features won't work. Regular dashboards do.
- ➖ 30 s integration timeout and 10 MB payload limit. Neither matters for metric pushes.
- ➖ More moving parts in Terraform (VPC Link, Cloud Map SRV records, ECS service registry).
- ➖ The URL is not pretty. Acceptable for a lab.
- 🔁 If a domain is added later, only the `base` layer changes. The `app` layer stays the same.

## Update 2026-12-14: what changed during implementation

- **An nginx container is the task's single entry point.** An ECS service can register only one port in Cloud Map, but both FastAPI and Grafana must be reachable.
- **FastAPI moved from `/api/` to `/ingest/`**, because Grafana uses `/api/` for its own requests.
- **Cloud Map and the route moved to the `app` layer.** The namespace creates a Route 53 hosted zone ($0.50/month), which is not charged if deleted within 12 hours. The `base` layer now has no fixed cost.
