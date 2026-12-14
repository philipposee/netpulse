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

variable "vpc_cidr" {
  description = "VPC address range."
  type        = string
  default     = "10.20.0.0/16"
}

variable "proxy_port" {
  description = "Port of the nginx container, the only port the task accepts traffic on."
  type        = number
  default     = 8080
}
