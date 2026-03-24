# Helios POC — Pod Identity Associations
# EKS Auto Mode uses Pod Identity (not IRSA) for workload IAM.
# This module is a placeholder for future Pod Identity associations
# if needed beyond what the capability roles provide.

terraform {
  source = "${get_terragrunt_dir()}/../../../modules/pod-identity"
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
  }
}

# No associations in this POC — capability roles (ArgoCD/ACK/kro) handle
# all required AWS permissions. Add entries here when workload pods need
# their own scoped IAM roles.
inputs = {
  cluster_name = dependency.cluster.outputs.cluster_name
  associations = {}
  tags         = local.env.tags
}
