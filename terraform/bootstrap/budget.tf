# The alert email lives only in SSM Parameter Store, never in Git or GitHub.
# Create it once by hand (see README.md) before the first apply.
# Note: Terraform state will contain the value; the state bucket is private and encrypted.
data "aws_ssm_parameter" "budget_email" {
  name            = var.budget_email_ssm_parameter
  with_decryption = true
}

resource "aws_budgets_budget" "monthly" {
  name         = "${var.project}-monthly"
  budget_type  = "COST"
  limit_amount = tostring(var.monthly_budget_usd)
  limit_unit   = "USD"
  time_unit    = "MONTHLY"

  notification {
    comparison_operator        = "GREATER_THAN"
    notification_type          = "ACTUAL"
    threshold                  = 80
    threshold_type             = "PERCENTAGE"
    subscriber_email_addresses = [data.aws_ssm_parameter.budget_email.value]
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    notification_type          = "FORECASTED"
    threshold                  = 100
    threshold_type             = "PERCENTAGE"
    subscriber_email_addresses = [data.aws_ssm_parameter.budget_email.value]
  }
}
