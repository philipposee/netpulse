resource "aws_cloudwatch_log_group" "app" {
  name              = "/${var.project}/app"
  retention_in_days = 7
}

resource "aws_ecs_cluster" "main" {
  name = var.project
}

resource "aws_ecs_cluster_capacity_providers" "main" {
  cluster_name       = aws_ecs_cluster.main.name
  capacity_providers = ["FARGATE_SPOT"]
}

locals {
  log_configuration = {
    for name in ["api", "prometheus", "grafana", "proxy"] : name => {
      logDriver = "awslogs"
      options = {
        "awslogs-group"         = aws_cloudwatch_log_group.app.name
        "awslogs-region"        = var.aws_region
        "awslogs-stream-prefix" = name
      }
    }
  }
}

# Containers in one task share localhost, exactly like docker-compose.yml.
resource "aws_ecs_task_definition" "main" {
  family                   = var.project
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = var.task_cpu
  memory                   = var.task_memory
  execution_role_arn       = data.aws_iam_role.ecs_execution.arn

  runtime_platform {
    operating_system_family = "LINUX"
    cpu_architecture        = "X86_64"
  }

  container_definitions = jsonencode([
    {
      name             = "api"
      image            = "${var.image_registry}-api:${var.image_tag}"
      essential        = true
      environment      = [{ name = "NETPULSE_METRIC_TTL_SECONDS", value = "120" }]
      secrets          = [{ name = "NETPULSE_API_TOKEN", valueFrom = "${local.ssm_prefix}/api-token" }]
      logConfiguration = local.log_configuration.api
      healthCheck = {
        command     = ["CMD", "python", "-c", "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8000/ingest/healthz', timeout=2)"]
        interval    = 15
        timeout     = 5
        retries     = 3
        startPeriod = 10
      }
    },
    {
      name             = "prometheus"
      image            = "${var.image_registry}-prometheus:${var.image_tag}"
      essential        = true
      logConfiguration = local.log_configuration.prometheus
    },
    {
      name      = "grafana"
      image     = "${var.image_registry}-grafana:${var.image_tag}"
      essential = true
      environment = [
        { name = "GF_SERVER_ROOT_URL", value = local.base.api_url },
        { name = "GF_SECURITY_ADMIN_USER", value = "admin" },
        { name = "GF_SECURITY_COOKIE_SECURE", value = "true" },
        { name = "GF_SECURITY_CSRF_TRUSTED_ORIGINS", value = local.public_host },
        { name = "GF_LIVE_MAX_CONNECTIONS", value = "0" }, # HTTP APIs don't support WebSockets
      ]
      secrets          = [{ name = "GF_SECURITY_ADMIN_PASSWORD", valueFrom = "${local.ssm_prefix}/grafana-admin-password" }]
      logConfiguration = local.log_configuration.grafana
      healthCheck = {
        command     = ["CMD-SHELL", "wget -q -O /dev/null http://127.0.0.1:3000/api/health || exit 1"]
        interval    = 15
        timeout     = 5
        retries     = 5
        startPeriod = 60
      }
    },
    {
      name         = "proxy"
      image        = "${var.image_registry}-proxy:${var.image_tag}"
      essential    = true
      portMappings = [{ containerPort = local.base.proxy_port, protocol = "tcp" }]
      dependsOn = [
        { containerName = "api", condition = "HEALTHY" },
        { containerName = "grafana", condition = "HEALTHY" },
      ]
      logConfiguration = local.log_configuration.proxy
      healthCheck = {
        command     = ["CMD-SHELL", "wget -q -O /dev/null http://127.0.0.1:${local.base.proxy_port}/ingest/healthz || exit 1"]
        interval    = 15
        timeout     = 5
        retries     = 3
        startPeriod = 10
      }
    },
  ])
}

resource "aws_ecs_service" "main" {
  name            = var.project
  cluster         = aws_ecs_cluster.main.id
  task_definition = aws_ecs_task_definition.main.arn
  desired_count   = 1

  # Metrics live in memory, so two tasks must never serve side by side: stop old, start new.
  deployment_minimum_healthy_percent = 0
  deployment_maximum_percent         = 100
  wait_for_steady_state              = true

  capacity_provider_strategy {
    capacity_provider = "FARGATE_SPOT"
    weight            = 1
  }

  deployment_circuit_breaker {
    enable   = true
    rollback = false
  }

  network_configuration {
    subnets          = local.base.public_subnet_ids
    security_groups  = [local.base.task_security_group_id]
    assign_public_ip = true # outbound image pulls; the security group blocks inbound
  }

  service_registries {
    registry_arn   = aws_service_discovery_service.proxy.arn
    container_name = "proxy"
    container_port = local.base.proxy_port
  }

  timeouts {
    create = "15m"
    update = "15m"
    delete = "15m"
  }

  depends_on = [aws_ecs_cluster_capacity_providers.main]
}
