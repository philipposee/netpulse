mock_provider "aws" {
  mock_data "aws_iam_policy_document" {
    defaults = { json = "{}" }
  }
  mock_data "aws_caller_identity" {
    defaults = { account_id = "123456789012" }
  }
}

run "oidc_trust_is_limited_to_one_repo_and_environment" {
  command = plan

  assert {
    condition     = local.allowed_subjects == ["repo:philipposee@6731229/netpulse@1496384003:environment:aws"]
    error_message = "The deploy role must be assumable only from this repo's aws environment."
  }
}
