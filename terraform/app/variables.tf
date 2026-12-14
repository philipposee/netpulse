variable "aws_region" {
  description = "AWS region for all resources."
  type        = string
  default     = "eu-central-1"
}

variable "project" {
  description = "Short project name, used as a prefix for resource names and tags."
  type        = string
  default     = "netpulse"
}

variable "state_bucket" {
  description = "S3 bucket with the Terraform state, used to read the base layer's outputs."
  type        = string
}

variable "image_registry" {
  description = "Registry path and prefix of the container images."
  type        = string
  default     = "ghcr.io/philipposee/netpulse"
}

variable "image_tag" {
  description = "Image tag to run: the Git commit SHA built by build-push.yml."
  type        = string
}

variable "task_cpu" {
  description = "Fargate CPU units for the whole task."
  type        = number
  default     = 512
}

variable "task_memory" {
  description = "Fargate memory (MiB) for the whole task."
  type        = number
  default     = 1024
}
