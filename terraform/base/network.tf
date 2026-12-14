data "aws_availability_zones" "available" {
  state = "available"

  filter {
    name   = "opt-in-status"
    values = ["opt-in-not-required"]
  }
}

resource "aws_vpc" "main" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true # required by the Cloud Map private DNS namespace

  tags = { Name = var.project }
}

resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id

  tags = { Name = var.project }
}

# Public subnets only: the task needs outbound internet to pull images, and a NAT
# gateway would cost more than everything else combined. Security groups block inbound.
resource "aws_subnet" "public" {
  count = 2

  vpc_id            = aws_vpc.main.id
  cidr_block        = cidrsubnet(var.vpc_cidr, 8, count.index)
  availability_zone = data.aws_availability_zones.available.names[count.index]

  tags = { Name = "${var.project}-public-${count.index}" }
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main.id
  }

  tags = { Name = "${var.project}-public" }
}

resource "aws_route_table_association" "public" {
  count = 2

  subnet_id      = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public.id
}

# Strip the rules AWS adds to the default security group, so nothing can rely on it.
resource "aws_default_security_group" "default" {
  vpc_id = aws_vpc.main.id
}

# --- API Gateway VPC Link -> task, one port only ---

resource "aws_security_group" "vpc_link" {
  name        = "${var.project}-vpc-link"
  description = "API Gateway VPC Link"
  vpc_id      = aws_vpc.main.id

  tags = { Name = "${var.project}-vpc-link" }
}

resource "aws_security_group" "task" {
  name        = "${var.project}-task"
  description = "ECS task"
  vpc_id      = aws_vpc.main.id

  tags = { Name = "${var.project}-task" }
}

resource "aws_vpc_security_group_egress_rule" "vpc_link_to_task" {
  security_group_id            = aws_security_group.vpc_link.id
  description                  = "To the proxy container"
  referenced_security_group_id = aws_security_group.task.id
  ip_protocol                  = "tcp"
  from_port                    = var.proxy_port
  to_port                      = var.proxy_port
}

resource "aws_vpc_security_group_ingress_rule" "task_from_vpc_link" {
  security_group_id            = aws_security_group.task.id
  description                  = "From API Gateway only"
  referenced_security_group_id = aws_security_group.vpc_link.id
  ip_protocol                  = "tcp"
  from_port                    = var.proxy_port
  to_port                      = var.proxy_port
}

resource "aws_vpc_security_group_egress_rule" "task_https" {
  security_group_id = aws_security_group.task.id
  description       = "GHCR, SSM and CloudWatch Logs"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
}
