variable "aws_region" {
  description = "AWS region for all regional resources."
  type        = string
  default     = "eu-central-1"
}

variable "project" {
  description = "Short project name, used as a prefix for resource names and tags."
  type        = string
  default     = "netpulse"
}

variable "github_owner" {
  description = "GitHub user or organization that owns the repository."
  type        = string
  default     = "philipposee"
}

variable "github_repo" {
  description = "GitHub repository name (without owner)."
  type        = string
  default     = "netpulse"
}

# Public numeric IDs, part of the OIDC subject. Look them up with:
#   curl -s https://api.github.com/repos/<owner>/<repo>
variable "github_owner_id" {
  description = "Numeric GitHub ID of the repository owner."
  type        = string
  default     = "6731229"
}

variable "github_repo_id" {
  description = "Numeric GitHub ID of the repository."
  type        = string
  default     = "1496384003"
}

variable "github_environment" {
  description = "GitHub Actions environment whose jobs may assume the deploy role."
  type        = string
  default     = "aws"
}

variable "monthly_budget_usd" {
  description = "Monthly cost budget in USD. Alerts fire at 80% actual and 100% forecasted."
  type        = number
  default     = 5
}

variable "budget_email_ssm_parameter" {
  description = "Name of the SSM parameter holding the budget alert email (created manually, never committed)."
  type        = string
  default     = "/netpulse/budget-alert-email"
}
