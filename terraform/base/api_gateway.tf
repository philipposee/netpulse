# The API keeps its URL for as long as this layer exists. Routes are added by the app
# layer, so between deployments every request simply gets a 404.

resource "aws_apigatewayv2_api" "main" {
  name          = var.project
  description   = "NetPulse public HTTPS entry point"
  protocol_type = "HTTP"
}

resource "aws_apigatewayv2_vpc_link" "main" {
  name               = var.project
  subnet_ids         = aws_subnet.public[*].id
  security_group_ids = [aws_security_group.vpc_link.id]
}

resource "aws_cloudwatch_log_group" "api_access" {
  name              = "/${var.project}/api-access"
  retention_in_days = 7
}

resource "aws_apigatewayv2_stage" "default" {
  api_id      = aws_apigatewayv2_api.main.id
  name        = "$default"
  auto_deploy = true

  # Caps both abuse and cost. A Grafana page load is a burst of roughly 100 requests.
  default_route_settings {
    throttling_rate_limit  = 50
    throttling_burst_limit = 200
  }

  access_log_settings {
    destination_arn = aws_cloudwatch_log_group.api_access.arn
    format = jsonencode({
      requestId        = "$context.requestId"
      time             = "$context.requestTime"
      method           = "$context.httpMethod"
      path             = "$context.path"
      status           = "$context.status"
      latencyMs        = "$context.responseLatency"
      integrationError = "$context.integrationErrorMessage"
    })
  }
}
