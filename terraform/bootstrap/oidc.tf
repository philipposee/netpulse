# GitHub Actions -> AWS federation. No long-lived AWS keys are stored in GitHub.

resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
}

locals {
  # Repositories created since mid-2026 send immutable subjects that include the numeric
  # owner and repository IDs, so a deleted and re-registered name can't assume this role.
  # Only jobs running in the protected "aws" environment are accepted.
  allowed_subjects = [
    "repo:${var.github_owner}@${var.github_owner_id}/${var.github_repo}@${var.github_repo_id}:environment:${var.github_environment}",
  ]

  name_prefix = var.project
}

data "aws_iam_policy_document" "github_trust" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = local.allowed_subjects
    }
  }
}

resource "aws_iam_role" "github_deploy" {
  name                 = "${local.name_prefix}-github-deploy"
  description          = "Assumed by GitHub Actions (OIDC) to manage the base and app Terraform layers."
  assume_role_policy   = data.aws_iam_policy_document.github_trust.json
  max_session_duration = 3600
}

data "aws_iam_policy_document" "github_deploy" {
  # --- Terraform remote state ---
  statement {
    sid       = "StateBucketList"
    actions   = ["s3:ListBucket"]
    resources = [aws_s3_bucket.tfstate.arn]
  }

  statement {
    sid     = "StateObjects"
    actions = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = [
      # Not bootstrap/*: CI must not read or change the layer that defines its own permissions.
      "${aws_s3_bucket.tfstate.arn}/base/*",
      "${aws_s3_bucket.tfstate.arn}/app/*",
    ]
  }

  # --- Regional services used by the base and app layers, locked to one region ---
  statement {
    sid = "RegionalServices"
    actions = [
      "ec2:*",
      "ecs:*",
      "apigateway:*",
      "servicediscovery:*",
      "logs:*",
      "cloudwatch:*",
    ]
    resources = ["*"]

    condition {
      test     = "StringEquals"
      variable = "aws:RequestedRegion"
      values   = [var.aws_region]
    }
  }

  # Cloud Map private DNS namespaces create Route 53 private hosted zones (global service).
  statement {
    sid = "Route53ForCloudMap"
    actions = [
      "route53:CreateHostedZone",
      "route53:DeleteHostedZone",
      "route53:GetHostedZone",
      "route53:ListHostedZonesByName",
      "route53:ChangeResourceRecordSets",
      "route53:ListResourceRecordSets",
      "route53:GetChange",
      "route53:AssociateVPCWithHostedZone",
      "route53:DisassociateVPCFromHostedZone",
      "route53:ChangeTagsForResource",
      "route53:ListTagsForResource",
    ]
    resources = ["*"]
  }

  # Route 53 and Cloud Map look up the VPC on our behalf, possibly from another region.
  statement {
    sid       = "DescribeVpcs"
    actions   = ["ec2:DescribeVpcs", "ec2:DescribeRegions"]
    resources = ["*"]
  }

  # --- IAM: CI can hand the one existing task role to ECS, but can't create or edit roles ---
  statement {
    sid       = "ReadEcsExecutionRole"
    actions   = ["iam:GetRole"]
    resources = [aws_iam_role.ecs_execution.arn]
  }

  statement {
    sid       = "PassEcsExecutionRole"
    actions   = ["iam:PassRole"]
    resources = [aws_iam_role.ecs_execution.arn]

    condition {
      test     = "StringEquals"
      variable = "iam:PassedToService"
      values   = ["ecs-tasks.amazonaws.com"]
    }
  }

  # AWS services create their service-linked roles on first use.
  statement {
    sid       = "ServiceLinkedRoles"
    actions   = ["iam:CreateServiceLinkedRole"]
    resources = ["arn:aws:iam::${local.account_id}:role/aws-service-role/*"]

    condition {
      test     = "StringLike"
      variable = "iam:AWSServiceName"
      values   = ["ecs.amazonaws.com", "servicediscovery.amazonaws.com", "ops.apigateway.amazonaws.com"]
    }
  }

  # --- Cost guardrails: explicitly forbid the expensive things this project never needs ---
  statement {
    sid    = "DenyExpensiveResources"
    effect = "Deny"
    actions = [
      "ec2:RunInstances",
      "ec2:CreateNatGateway",
      "ec2:AllocateAddress",
      "ec2:CreateVpcEndpoint",
      "elasticloadbalancing:*",
      "rds:*",
      "eks:*",
    ]
    resources = ["*"]
  }
}

resource "aws_iam_role_policy" "github_deploy" {
  name   = "${local.name_prefix}-github-deploy"
  role   = aws_iam_role.github_deploy.id
  policy = data.aws_iam_policy_document.github_deploy.json
}
