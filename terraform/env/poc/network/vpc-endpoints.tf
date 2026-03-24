# VPC Endpoints for AWS services
# Keeps traffic within the AWS network — reduces NAT charges and improves security.
#
# NOTE ON RESOURCE REFERENCES:
# This file is placed in the same Terragrunt working directory as the sourced
# terraform-aws-modules/vpc module. In that context there is NO module.vpc block;
# the VPC module IS the root module, so its resources are referenced directly.
# Internal names come from vpc module v5.x:
#   VPC:               aws_vpc.this[0]
#   Private subnets:   aws_subnet.private[*]
#   Private RTBs:      aws_route_table.private[*]
#   Public RTBs:       aws_route_table.public[*]

data "aws_region" "current" {}

# Security group shared by all interface endpoints
resource "aws_security_group" "vpc_endpoints" {
  name_prefix = "${var.name}-vpc-endpoints-"
  description = "Security group for VPC endpoints"
  vpc_id      = aws_vpc.this[0].id

  ingress {
    description = "HTTPS from VPC"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = [var.cidr]
  }

  egress {
    description = "All outbound"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(var.tags, {
    Name      = "${var.name}-vpc-endpoints-sg"
    Component = "vpc-endpoints"
  })

  lifecycle {
    create_before_destroy = true
  }
}

# ECR API endpoint (required for image pulls — auth token)
resource "aws_vpc_endpoint" "ecr_api" {
  vpc_id             = aws_vpc.this[0].id
  service_name       = "com.amazonaws.${data.aws_region.current.name}.ecr.api"
  vpc_endpoint_type  = "Interface"
  subnet_ids         = aws_subnet.private[*].id
  security_group_ids = [aws_security_group.vpc_endpoints.id]

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect    = "Allow"
        Principal = "*"
        Action = [
          "ecr:GetAuthorizationToken",
          "ecr:BatchCheckLayerAvailability",
          "ecr:GetDownloadUrlForLayer",
          "ecr:BatchGetImage"
        ]
        Resource = "*"
      }
    ]
  })

  tags = merge(var.tags, {
    Name    = "${var.name}-ecr-api-endpoint"
    Service = "ecr"
  })
}

# ECR Docker endpoint (required for image layer pulls)
resource "aws_vpc_endpoint" "ecr_dkr" {
  vpc_id             = aws_vpc.this[0].id
  service_name       = "com.amazonaws.${data.aws_region.current.name}.ecr.dkr"
  vpc_endpoint_type  = "Interface"
  subnet_ids         = aws_subnet.private[*].id
  security_group_ids = [aws_security_group.vpc_endpoints.id]

  tags = merge(var.tags, {
    Name    = "${var.name}-ecr-dkr-endpoint"
    Service = "ecr"
  })
}

# S3 gateway endpoint (no charge — required for ECR layer storage and ACK S3 demo)
resource "aws_vpc_endpoint" "s3" {
  vpc_id            = aws_vpc.this[0].id
  service_name      = "com.amazonaws.${data.aws_region.current.name}.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = concat(aws_route_table.private[*].id, aws_route_table.public[*].id)

  tags = merge(var.tags, {
    Name    = "${var.name}-s3-endpoint"
    Service = "s3"
  })
}

# STS endpoint (required for Pod Identity and IAM operations)
resource "aws_vpc_endpoint" "sts" {
  vpc_id             = aws_vpc.this[0].id
  service_name       = "com.amazonaws.${data.aws_region.current.name}.sts"
  vpc_endpoint_type  = "Interface"
  subnet_ids         = aws_subnet.private[*].id
  security_group_ids = [aws_security_group.vpc_endpoints.id]

  tags = merge(var.tags, {
    Name    = "${var.name}-sts-endpoint"
    Service = "sts"
  })
}

# SSM endpoint (required for EKS Auto Mode node management)
resource "aws_vpc_endpoint" "ssm" {
  vpc_id             = aws_vpc.this[0].id
  service_name       = "com.amazonaws.${data.aws_region.current.name}.ssm"
  vpc_endpoint_type  = "Interface"
  subnet_ids         = aws_subnet.private[*].id
  security_group_ids = [aws_security_group.vpc_endpoints.id]

  tags = merge(var.tags, {
    Name    = "${var.name}-ssm-endpoint"
    Service = "ssm"
  })
}

resource "aws_vpc_endpoint" "ssmmessages" {
  vpc_id             = aws_vpc.this[0].id
  service_name       = "com.amazonaws.${data.aws_region.current.name}.ssmmessages"
  vpc_endpoint_type  = "Interface"
  subnet_ids         = aws_subnet.private[*].id
  security_group_ids = [aws_security_group.vpc_endpoints.id]

  tags = merge(var.tags, {
    Name    = "${var.name}-ssmmessages-endpoint"
    Service = "ssm"
  })
}

resource "aws_vpc_endpoint" "ec2messages" {
  vpc_id             = aws_vpc.this[0].id
  service_name       = "com.amazonaws.${data.aws_region.current.name}.ec2messages"
  vpc_endpoint_type  = "Interface"
  subnet_ids         = aws_subnet.private[*].id
  security_group_ids = [aws_security_group.vpc_endpoints.id]

  tags = merge(var.tags, {
    Name    = "${var.name}-ec2messages-endpoint"
    Service = "ec2"
  })
}
