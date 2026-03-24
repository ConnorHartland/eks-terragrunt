# Helios POC - Network Infrastructure
# VPC, subnets, NAT gateway, VPC endpoints, and flow logs

terraform {
  source = "tfr:///terraform-aws-modules/vpc/aws?version=5.15.0"
}

include "root" {
  path = find_in_parent_folders()
}

include "env" {
  path = find_in_parent_folders("env.hcl")
}

locals {
  env = read_terragrunt_config(find_in_parent_folders("env.hcl")).locals
}

inputs = {
  name = "${local.env.cluster_name}-vpc"
  cidr = local.env.vpc_cidr

  azs             = local.env.azs
  private_subnets = local.env.private_subnets
  public_subnets  = local.env.public_subnets
  database_subnets = local.env.database_subnets

  # NAT Gateway configuration (single for POC cost optimization)
  enable_nat_gateway = true
  single_nat_gateway = local.env.single_nat_gateway
  enable_vpn_gateway = false

  # DNS settings (required for EKS)
  enable_dns_hostnames = true
  enable_dns_support   = true

  # Create database subnet group for RDS
  create_database_subnet_group = true
  create_database_subnet_route_table = true

  # Internet Gateway
  create_igw = true

  # EKS subnet tags for Auto Mode auto-discovery
  # Reference: https://docs.aws.amazon.com/eks/latest/userguide/alb-ingress.html
  public_subnet_tags = {
    "kubernetes.io/role/elb" = "1"
    "kubernetes.io/cluster/${local.env.cluster_name}" = "shared"
    Type = "public"
  }

  private_subnet_tags = {
    "kubernetes.io/role/internal-elb" = "1"
    "kubernetes.io/cluster/${local.env.cluster_name}" = "shared"
    Type = "private"
  }

  database_subnet_tags = {
    Type = "database"
  }

  # VPC Flow Logs for audit compliance (NIST AU-2)
  enable_flow_log                      = local.env.enable_flow_logs
  create_flow_log_cloudwatch_iam_role  = true
  create_flow_log_cloudwatch_log_group = true
  flow_log_destination_type            = "cloud-watch-logs"
  flow_log_cloudwatch_log_group_retention_in_days = local.env.flow_logs_retention_days

  # VPC Endpoints to avoid NAT charges and improve security
  # Reference: https://docs.aws.amazon.com/eks/latest/userguide/private-clusters.html
  enable_dhcp_options = true

  # Tags
  tags = merge(local.env.tags, {
    Name = "${local.env.cluster_name}-vpc"
    Component = "networking"
    # NIST SC-7 - Network boundary protection
    Purpose = "network-segmentation"
  })

  vpc_tags = {
    Name = "${local.env.cluster_name}-vpc"
  }

  igw_tags = {
    Name = "${local.env.cluster_name}-igw"
  }

  nat_gateway_tags = {
    Name = "${local.env.cluster_name}-nat"
  }

  nat_eip_tags = {
    Name = "${local.env.cluster_name}-nat-eip"
  }
}
