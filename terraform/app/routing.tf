# Cloud Map tells API Gateway the current IP and port of the task.
#
# This is in the app layer because a private DNS namespace creates a Route 53 hosted
# zone ($0.50/month), which AWS doesn't charge for if it is deleted within 12 hours.
resource "aws_service_discovery_private_dns_namespace" "main" {
  name        = "${var.project}.internal"
  description = "NetPulse service discovery"
  vpc         = local.base.vpc_id
}

resource "aws_service_discovery_service" "proxy" {
  name          = "proxy"
  force_destroy = true

  dns_config {
    namespace_id   = aws_service_discovery_private_dns_namespace.main.id
    routing_policy = "MULTIVALUE"

    # SRV, not A: API Gateway needs the port as well as the IP.
    dns_records {
      type = "SRV"
      ttl  = 10
    }
  }

  # ECS reports container health here, so API Gateway only gets healthy tasks.
  health_check_custom_config {
    failure_threshold = 1
  }
}

resource "aws_apigatewayv2_integration" "proxy" {
  api_id             = local.base.api_id
  integration_type   = "HTTP_PROXY"
  integration_method = "ANY"
  integration_uri    = aws_service_discovery_service.proxy.arn
  connection_type    = "VPC_LINK"
  connection_id      = local.base.vpc_link_id
}

resource "aws_apigatewayv2_route" "default" {
  api_id    = local.base.api_id
  route_key = "$default"
  target    = "integrations/${aws_apigatewayv2_integration.proxy.id}"
}
