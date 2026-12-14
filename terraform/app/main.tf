data "aws_caller_identity" "current" {}

data "terraform_remote_state" "base" {
  backend = "s3"

  config = {
    bucket = var.state_bucket
    key    = "base/terraform.tfstate"
    region = var.aws_region
  }
}

data "aws_iam_role" "ecs_execution" {
  name = "${var.project}-ecs-execution" # created by the bootstrap layer
}

locals {
  base        = data.terraform_remote_state.base.outputs
  public_host = trimprefix(local.base.api_url, "https://")

  # Only the ARNs are used here. ECS reads the values at startup, so secrets never enter Terraform state.
  ssm_prefix = "arn:aws:ssm:${var.aws_region}:${data.aws_caller_identity.current.account_id}:parameter/${var.project}/app"
}
