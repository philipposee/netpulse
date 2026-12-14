# Used by ECS itself to start the task: read two secrets and write container logs.
# It lives here, not in the app layer, so that CI needs no permission to write IAM.
# The containers get no AWS permissions at all (there is no task role).

data "aws_iam_policy_document" "ecs_execution_trust" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ecs-tasks.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }
  }
}

resource "aws_iam_role" "ecs_execution" {
  name               = "${var.project}-ecs-execution"
  description        = "Lets ECS read the app secrets and write container logs."
  assume_role_policy = data.aws_iam_policy_document.ecs_execution_trust.json
}

data "aws_iam_policy_document" "ecs_execution" {
  statement {
    sid       = "ReadAppSecrets"
    actions   = ["ssm:GetParameters"]
    resources = ["arn:aws:ssm:${var.aws_region}:${local.account_id}:parameter/${var.project}/app/*"]
  }

  statement {
    sid       = "WriteContainerLogs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["arn:aws:logs:${var.aws_region}:${local.account_id}:log-group:/${var.project}/app:*"]
  }
}

resource "aws_iam_role_policy" "ecs_execution" {
  name   = "${var.project}-ecs-execution"
  role   = aws_iam_role.ecs_execution.id
  policy = data.aws_iam_policy_document.ecs_execution.json
}
