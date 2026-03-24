# Helios POC - EKS Capabilities (ArgoCD, ACK, kro)
# Creates IAM roles and aws_eks_capability resources for all three managed capabilities.
# Requires AWS provider >= 5.82 (this project pins ~> 6.37).

terraform {
  source = "${get_terragrunt_dir()}/../../../modules/eks-capabilities"
}

include "root" {
  path = find_in_parent_folders()
}

locals {
  env = read_terragrunt_config(find_in_parent_folders("env.hcl")).locals
}

dependency "cluster" {
  config_path = "../cluster"

  mock_outputs = {
    cluster_name = "helios-poc"
    cluster_arn  = "arn:aws:eks:us-west-2:123456789012:cluster/helios-poc"
  }
}

inputs = {
  cluster_name     = dependency.cluster.outputs.cluster_name
  cluster_arn      = dependency.cluster.outputs.cluster_arn
  argocd_namespace = local.env.eks_capabilities.argocd.namespace
  tags             = local.env.tags
}
