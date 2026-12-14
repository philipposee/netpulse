output "state_bucket" {
  description = "S3 bucket holding Terraform state for all layers."
  value       = aws_s3_bucket.tfstate.bucket
}

output "github_deploy_role_arn" {
  description = "Set as the AWS_DEPLOY_ROLE_ARN variable in the GitHub repo (Settings > Secrets and variables > Actions > Variables)."
  value       = aws_iam_role.github_deploy.arn
}

output "aws_region" {
  value = var.aws_region
}

output "backend_hcl" {
  description = "Paste into terraform/backend.hcl (git-ignored) to init the other layers locally."
  value       = <<-EOT
    bucket       = "${aws_s3_bucket.tfstate.bucket}"
    region       = "${var.aws_region}"
    encrypt      = true
    use_lockfile = true
  EOT
}
