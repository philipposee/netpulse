# NetPulse

Home-network monitoring with an ephemeral AWS backend, built as a hands-on DevOps / SRE lab.

**Stack:** Python · FastAPI · Prometheus · Grafana · Docker · AWS ECS Fargate (Spot) · API Gateway · Terraform · GitHub Actions (OIDC) · GHCR

> Status: the local stack works (agent → API → Prometheus → Grafana). The AWS layers and the deploy/destroy workflows are written and pass mocked tests, but have not been deployed yet.

## Architecture

```
 Home network                    AWS (eu-central-1)
┌────────────────┐              ┌──────────────────────────────────────────────────┐
│ Python agent   │ HTTPS (push) │ API Gateway ── VPC Link ── Cloud Map             │
│ (macOS)        │ ───────────▶ │ (persistent URL)               │                 │
│ ping/DNS/HTTP  │              │                                ▼                 │
└────────────────┘              │   ECS Fargate Spot task (ephemeral)              │
                                │   nginx ─┬─ /ingest/ ─▶ FastAPI ◀── Prometheus   │
  Browser ──── HTTPS ─────────▶ │          └─ /  ───────▶ Grafana ─────────┘       │
                                └──────────────────────────────────────────────────┘
```

- **Push model:** the agent only makes outbound HTTPS calls. No inbound ports, no port forwarding, no VPN.
- **No domain needed:** API Gateway's `execute-api` URL gives TLS for free and stays the same across deploys.
- **Cost:** nothing that is billed by the hour is kept running. See [ADR-001](docs/adr/001-ingress-api-gateway.md).

### Terraform layers

| Layer | Lifecycle | Contents | Idle cost |
|---|---|---|---|
| `terraform/bootstrap` | one-time, local | S3 state bucket, GitHub OIDC provider, IAM roles, AWS Budget | ~$0 |
| `terraform/base` | persistent | VPC, subnets, SGs, API Gateway, VPC Link | ~$0 |
| `terraform/app` | **ephemeral** | ECS cluster, task definition, Fargate Spot service, Cloud Map, routes, logs | $0 when destroyed |

## Repository layout

```
agent/        Local network monitoring agent (runs on macOS)
api/          FastAPI ingestion service
proxy/        nginx: one entry point for Grafana and the API
monitoring/   Prometheus config + Grafana provisioning (dashboards as code)
terraform/    bootstrap / base / app layers + shared modules
.github/      CI/CD workflows
docs/adr/     Architecture Decision Records
```

## Run locally

You can run the whole stack on your machine without an AWS account. Requires Docker and Python ≥ 3.12.

```bash
make setup        # virtualenvs for agent + api
make env          # .env with random secrets, agent/config.yaml from the example
                  # -> edit agent/config.yaml: set your router IP
make agent-once   # sanity check: collect once and print the JSON (sends nothing)
make up           # the whole stack in Docker
make agent        # start pushing every 30 s (Ctrl+C to stop)
```

Open Grafana at http://localhost:3000 (user `admin`, password in `.env`) and the API docs at http://localhost:3000/ingest/docs. Run `make down` to remove everything.

If a port is already in use on your machine, set `NETPULSE_PORT` or `NETPULSE_PROMETHEUS_PORT` in `.env`.

The agent runs **natively on macOS**, not in Docker, so it sees the real home network. Ping uses unprivileged ICMP sockets, so it needs no `sudo`.

### Metrics

| Metric | Labels |
|---|---|
| `netpulse_ping_up`, `netpulse_ping_packet_loss_ratio`, `netpulse_ping_jitter_seconds` | agent, name, target |
| `netpulse_ping_rtt_seconds` | agent, name, target, stat=`min\|avg\|max` |
| `netpulse_dns_up`, `netpulse_dns_lookup_seconds` | agent, resolver, query |
| `netpulse_http_up`, `netpulse_http_duration_seconds`, `netpulse_http_status_code` | agent, name, url |
| `netpulse_agent_last_push_timestamp_seconds` | agent |

Series expire 120 s after the last push, so a stopped agent shows as "offline" and not as stale values. See [ADR-002](docs/adr/002-push-to-prometheus.md).

## Bootstrap (one-time)

Prerequisites: Terraform ≥ 1.11, AWS CLI with admin credentials for your account (only for this step).

**1. Store the budget alert email in SSM** (it never goes into Git or GitHub):

```bash
aws ssm put-parameter \
  --region eu-central-1 \
  --name /netpulse/budget-alert-email \
  --type SecureString \
  --value "you@example.com"
```

**2. First apply with local state** (the layer creates its own state bucket):

```bash
cd terraform/bootstrap
mv backend.tf backend.tf.off
terraform init
terraform plan
terraform apply
```

**3. Migrate bootstrap state into S3:**

```bash
terraform output -raw backend_hcl > ../backend.hcl   # git-ignored
mv backend.tf.off backend.tf
terraform init -migrate-state -backend-config=../backend.hcl
rm -f terraform.tfstate terraform.tfstate.backup
```

**4. Configure GitHub** (repo → Settings):

- **Environments** → create `aws`, and under *Deployment branches and tags* allow only `main`.
- **Secrets and variables → Actions → Variables** → add these *repository* variables:

| Variable | Value |
|---|---|
| `AWS_DEPLOY_ROLE_ARN` | `terraform output -raw github_deploy_role_arn` |
| `AWS_REGION` | `eu-central-1` |
| `TF_STATE_BUCKET` | `terraform output -raw state_bucket` |
| `MAX_AGE_HOURS` | optional, default `4`: destroy a forgotten deployment after this long |

**5. Store the app secrets** (copies the token and Grafana password from your `.env` to SSM):

```bash
make aws-secrets
```

**6. Create the ECS service-linked role**, only if this AWS account has never used ECS (an "already exists" style error is fine):

```bash
aws iam create-service-linked-role --aws-service-name ecs.amazonaws.com
```

**7. Make the images public.** After the first `build-push` run, open each of the four `netpulse-*` packages on your GitHub profile → Package settings → Change visibility → Public.

If you fork this repo, change the `github_*` defaults in `terraform/bootstrap/variables.tf` and `image_registry` in `terraform/app/variables.tf`.

## Deploy, use, destroy

1. **Actions → deploy → Run workflow.** It applies `base` and `app`, waits for healthy containers and runs smoke tests. The Grafana URL is in the run summary.
2. `make agent-cloud` starts the agent against AWS.
3. **Actions → destroy → Run workflow** when you are done. An hourly check also destroys deployments older than `MAX_AGE_HOURS`.

The URL stays the same between deployments unless you also destroy the base layer. Metrics history is lost on destroy, and also if AWS reclaims the Spot task.

## Security notes

- No AWS access keys in GitHub. Actions assume `netpulse-github-deploy` through OIDC, only from this repo's `aws` environment. The trust policy includes GitHub's immutable owner and repo IDs.
- The deploy role can't create or edit IAM roles, or read the bootstrap state. It is limited to one region and explicitly **denied** EC2 instances, NAT gateways, Elastic IPs, load balancers, RDS and EKS.
- The task accepts traffic only from the API Gateway VPC Link, on one port. The containers have no AWS permissions.
- App secrets live in SSM Parameter Store. ECS reads them at startup, so they never enter Terraform state.
- The state bucket is private, versioned, encrypted, and rejects non-TLS requests.
- GitHub Actions are pinned to commit SHAs.
