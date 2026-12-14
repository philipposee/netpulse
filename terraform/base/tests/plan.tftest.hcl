mock_provider "aws" {
  mock_data "aws_availability_zones" {
    defaults = { names = ["eu-central-1a", "eu-central-1b", "eu-central-1c"] }
  }
  mock_resource "aws_cloudwatch_log_group" {
    defaults = { arn = "arn:aws:logs:eu-central-1:123456789012:log-group:/netpulse/api-access" }
  }
}

run "task_is_reachable_only_through_the_vpc_link" {
  command = apply # against the mock provider, so IDs are known

  assert {
    condition     = aws_vpc_security_group_ingress_rule.task_from_vpc_link.referenced_security_group_id == aws_security_group.vpc_link.id
    error_message = "Only the VPC Link may reach the task."
  }

  assert {
    condition     = aws_vpc_security_group_ingress_rule.task_from_vpc_link.cidr_ipv4 == null
    error_message = "The task must not accept traffic from an IP range."
  }
}
