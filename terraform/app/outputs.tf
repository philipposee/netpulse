output "url" {
  description = "Public HTTPS URL: Grafana on /, ingestion API on /ingest/."
  value       = local.base.api_url
}

output "cluster_name" {
  value = aws_ecs_cluster.main.name
}
