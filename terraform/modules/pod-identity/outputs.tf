output "association_ids" {
  description = "Map of Pod Identity association IDs keyed by association name"
  value       = { for k, v in aws_eks_pod_identity_association.this : k => v.id }
}

output "association_arns" {
  description = "Map of Pod Identity association ARNs keyed by association name"
  value       = { for k, v in aws_eks_pod_identity_association.this : k => v.association_arn }
}
