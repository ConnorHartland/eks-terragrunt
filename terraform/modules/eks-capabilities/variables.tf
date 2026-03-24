variable "cluster_name" {
  description = "Name of the EKS cluster"
  type        = string

  validation {
    condition     = length(var.cluster_name) > 0 && length(var.cluster_name) <= 100
    error_message = "Cluster name must be between 1 and 100 characters."
  }
}

variable "cluster_arn" {
  description = "ARN of the EKS cluster (used to scope IAM trust policy conditions)"
  type        = string

  validation {
    condition     = can(regex("^arn:aws:eks:", var.cluster_arn))
    error_message = "Cluster ARN must be a valid EKS ARN."
  }
}

variable "argocd_namespace" {
  description = "Kubernetes namespace where the managed ArgoCD capability is installed"
  type        = string
  default     = "argocd"
}

variable "tags" {
  description = "Tags to apply to all resources"
  type        = map(string)
  default     = {}
}
