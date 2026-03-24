output "argocd_role_arn" {
  description = "ARN of the ArgoCD capability IAM role"
  value       = aws_iam_role.argocd.arn
}

output "ack_role_arn" {
  description = "ARN of the ACK capability IAM role"
  value       = aws_iam_role.ack.arn
}

output "kro_role_arn" {
  description = "ARN of the kro capability IAM role"
  value       = aws_iam_role.kro.arn
}

output "capability_role_arns" {
  description = "Map of all capability role ARNs"
  value = {
    argocd = aws_iam_role.argocd.arn
    ack    = aws_iam_role.ack.arn
    kro    = aws_iam_role.kro.arn
  }
}

output "argocd_capability_id" {
  description = "ID of the managed ArgoCD EKS capability"
  value       = aws_eks_capability.argocd.id
}

output "ack_capability_id" {
  description = "ID of the managed ACK EKS capability"
  value       = aws_eks_capability.ack.id
}

output "kro_capability_id" {
  description = "ID of the managed kro EKS capability"
  value       = aws_eks_capability.kro.id
}
