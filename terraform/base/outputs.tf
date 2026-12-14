output "api_url" {
  description = "Public HTTPS URL: Grafana on /, ingestion API on /ingest/."
  value       = aws_apigatewayv2_api.main.api_endpoint
}

output "api_id" {
  value = aws_apigatewayv2_api.main.id
}

output "vpc_link_id" {
  value = aws_apigatewayv2_vpc_link.main.id
}

output "vpc_id" {
  value = aws_vpc.main.id
}

output "public_subnet_ids" {
  value = aws_subnet.public[*].id
}

output "task_security_group_id" {
  value = aws_security_group.task.id
}

output "proxy_port" {
  value = var.proxy_port
}
