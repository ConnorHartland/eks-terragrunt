# Pod Identity Associations
# Creates aws_eks_pod_identity_association resources for workload pods that need
# AWS permissions beyond what the EKS capability roles provide.
#
# In this POC, ACK and kro permissions are handled by their capability roles.
# This module is the extension point if individual workload pods need scoped
# IAM roles (e.g., a microservice that writes directly to a specific S3 bucket).

resource "aws_eks_pod_identity_association" "this" {
  for_each = var.associations

  cluster_name    = var.cluster_name
  namespace       = each.value.namespace
  service_account = each.value.service_account
  role_arn        = each.value.role_arn

  tags = merge(var.tags, {
    Name      = "${var.cluster_name}-${each.key}-pod-identity"
    Namespace = each.value.namespace
  })
}
