# Partial S3 backend config: bucket/region come from terraform/backend.hcl (git-ignored).
#
# Chicken-and-egg: this layer creates the state bucket itself, so the very first
# apply must run with local state. See README.md "Bootstrap (one-time)":
#   1. rename this file to backend.tf.off, init + apply with local state
#   2. rename it back and run: terraform init -migrate-state -backend-config=../backend.hcl
terraform {
  backend "s3" {
    key = "bootstrap/terraform.tfstate"
  }
}
