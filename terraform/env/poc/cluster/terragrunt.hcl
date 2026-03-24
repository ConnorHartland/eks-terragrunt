# Helios POC - EKS Auto Mode Cluster
# Reference: https://github.com/terraform-aws-modules/terraform-aws-eks/tree/master/examples/eks-auto-mode

terraform {
  source = "tfr:///terraform-aws-modules/eks/aws?version=21.15.0"
}

include "root" {
  path = find_in_parent_folders()
}

locals {
  env = read_terragrunt_config(find_in_parent_folders("env.hcl")).locals
}

dependency "network" {
  config_path = "../network"

  mock_outputs = {
    vpc_id          = "vpc-00000000000000000"
    private_subnets = ["subnet-00000000000000001", "subnet-00000000000000002", "subnet-00000000000000003"]
  }
}

inputs = {
  cluster_name    = local.env.cluster_name
  cluster_version = local.env.cluster_version

  # VPC configuration
  vpc_id     = dependency.network.outputs.vpc_id
  subnet_ids = dependency.network.outputs.private_subnets

  # ============================================================
  # EKS Auto Mode Configuration
  # Auto Mode manages compute, networking, and storage.
  # Do NOT add VPC CNI, EBS CSI, CoreDNS, kube-proxy, or
  # ALB Controller as addons — Auto Mode handles all of these.
  # ============================================================
  compute_config = {
    enabled    = true
    node_pools = local.env.auto_mode_node_pools
  }

  # Auto Mode manages storage (EBS CSI)
  storage_config = {
    block_storage = {
      enabled = true
    }
  }

  # Empty — Auto Mode handles all addon lifecycle
  cluster_addons = {}

  # Do NOT create self-managed node groups, managed node groups, or Fargate profiles
  self_managed_node_groups = {}
  eks_managed_node_groups  = {}
  fargate_profiles         = {}

  # Auto Mode IAM resources
  create_node_iam_role            = false
  create_auto_mode_iam_resources  = true

  # ============================================================
  # Access Configuration
  # Use API mode (modern) — NOT ConfigMap (legacy aws-auth)
  # ============================================================
  authentication_mode                      = "API"
  enable_cluster_creator_admin_permissions = true

  # ============================================================
  # Endpoint Access
  # Public + private for POC. Production: private-only.
  # ============================================================
  cluster_endpoint_public_access  = local.env.cluster_endpoint_public_access
  cluster_endpoint_private_access = local.env.cluster_endpoint_private_access

  # ============================================================
  # Logging — all five types for compliance
  # NIST AU-2 — Audit Events
  # ============================================================
  cluster_enabled_log_types = local.env.cluster_enabled_log_types

  # ============================================================
  # Encryption — KMS envelope encryption for secrets
  # NIST SC-28 — Protection of Information at Rest
  # The module creates and manages the KMS key (create_kms_key = true).
  # This avoids the Terragrunt limitation where inputs become tfvars
  # and cannot reference Terraform resource attributes directly.
  # ============================================================
  create_kms_key                  = true
  kms_key_enable_key_rotation     = true  # NIST SC-12
  kms_key_deletion_window_in_days = local.env.kms_key_deletion_window
  kms_key_description             = "KMS key for EKS cluster ${local.env.cluster_name} secrets encryption"
  kms_key_aliases                 = ["alias/${local.env.cluster_name}-eks"]
  cluster_encryption_config = {
    resources = ["secrets"]
  }

  # Tags
  tags = merge(local.env.tags, {
    Component  = "eks-cluster"
    AutoMode   = "enabled"
    GithubRepo = "helios-poc"
  })
}
