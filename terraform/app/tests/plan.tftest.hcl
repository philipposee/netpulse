mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = { account_id = "123456789012" }
  }
  mock_data "aws_iam_role" {
    defaults = { arn = "arn:aws:iam::123456789012:role/netpulse-ecs-execution" }
  }
  mock_resource "aws_ecs_task_definition" {
    defaults = { arn = "arn:aws:ecs:eu-central-1:123456789012:task-definition/netpulse:1" }
  }
  mock_resource "aws_service_discovery_service" {
    defaults = { arn = "arn:aws:servicediscovery:eu-central-1:123456789012:service/srv-test" }
  }
}

override_data {
  target = data.terraform_remote_state.base
  values = {
    outputs = {
      api_url                = "https://abc123.execute-api.eu-central-1.amazonaws.com"
      api_id                 = "abc123"
      vpc_link_id            = "link123"
      vpc_id                 = "vpc-123"
      public_subnet_ids      = ["subnet-1", "subnet-2"]
      task_security_group_id = "sg-123"
      proxy_port             = 8080
    }
  }
}

variables {
  state_bucket = "test"
  image_tag    = "abc"
}

run "task_definition" {
  command = apply # against the mock provider

  assert {
    condition = [for c in jsondecode(aws_ecs_task_definition.main.container_definitions) : c.image] == [
      for n in ["api", "prometheus", "grafana", "proxy"] : "ghcr.io/philipposee/netpulse-${n}:abc"
    ]
    error_message = "All four containers must run the requested image tag."
  }

  assert {
    condition     = [for c in jsondecode(aws_ecs_task_definition.main.container_definitions) : c.name if can(c.portMappings[0])] == ["proxy"]
    error_message = "Only the proxy may expose a port."
  }

  assert {
    condition     = one(aws_ecs_service.main.capacity_provider_strategy).capacity_provider == "FARGATE_SPOT"
    error_message = "The service must run on Fargate Spot."
  }
}
