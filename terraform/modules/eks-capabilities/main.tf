# EKS Capabilities — IAM Roles + aws_eks_capability resources
# Requires AWS provider >= 5.82 (6.x in this project).

data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id
  region     = data.aws_region.current.name
}

# =============================================================================
# ArgoCD Capability
# =============================================================================
resource "aws_iam_role" "argocd" {
  name = "${var.cluster_name}-argocd-capability"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "capabilities.eks.amazonaws.com"
        }
        Action = ["sts:AssumeRole", "sts:TagSession"]
        Condition = {
          StringEquals = {
            "aws:SourceArn" = var.cluster_arn
          }
        }
      }
    ]
  })

  tags = merge(var.tags, {
    Name       = "${var.cluster_name}-argocd-capability"
    Capability = "argocd"
  })
}

resource "aws_eks_capability" "argocd" {
  cluster_name = var.cluster_name
  type         = "ARGOCD"
  role_arn     = aws_iam_role.argocd.arn

  configuration {
    argo_cd {
      namespace = var.argocd_namespace
    }
  }

  # POC: clean teardown removes the managed ArgoCD installation
  delete_propagation_policy = "DELETE"

  tags = merge(var.tags, {
    Name       = "${var.cluster_name}-argocd-capability"
    Capability = "argocd"
  })
}

# =============================================================================
# ACK Capability
# Manages S3, RDS, and Secrets Manager for the demo ACK resources.
# =============================================================================
resource "aws_iam_role" "ack" {
  name = "${var.cluster_name}-ack-capability"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "capabilities.eks.amazonaws.com"
        }
        Action = ["sts:AssumeRole", "sts:TagSession"]
        Condition = {
          StringEquals = {
            "aws:SourceArn" = var.cluster_arn
          }
        }
      }
    ]
  })

  tags = merge(var.tags, {
    Name       = "${var.cluster_name}-ack-capability"
    Capability = "ack"
  })
}

resource "aws_iam_role_policy_attachment" "ack_s3" {
  role       = aws_iam_role.ack.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonS3FullAccess"
}

resource "aws_iam_role_policy_attachment" "ack_rds" {
  role       = aws_iam_role.ack.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonRDSFullAccess"
}

# Scoped Secrets Manager policy — ACK writes RDS credentials to K8s secrets via
# Secrets Manager field export. Restricted to helios-poc-* prefix.
resource "aws_iam_policy" "ack_secrets" {
  name        = "${var.cluster_name}-ack-secrets"
  description = "Allow ACK to manage secrets for RDS credentials"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "secretsmanager:CreateSecret",
          "secretsmanager:DeleteSecret",
          "secretsmanager:DescribeSecret",
          "secretsmanager:GetSecretValue",
          "secretsmanager:PutSecretValue",
          "secretsmanager:UpdateSecret",
          "secretsmanager:TagResource"
        ]
        Resource = "arn:aws:secretsmanager:${local.region}:${local.account_id}:secret:helios-poc-*"
      }
    ]
  })

  tags = merge(var.tags, {
    Name       = "${var.cluster_name}-ack-secrets"
    Capability = "ack"
  })
}

resource "aws_iam_role_policy_attachment" "ack_secrets" {
  role       = aws_iam_role.ack.name
  policy_arn = aws_iam_policy.ack_secrets.arn
}

resource "aws_eks_capability" "ack" {
  cluster_name = var.cluster_name
  type         = "ACK"
  role_arn     = aws_iam_role.ack.arn

  delete_propagation_policy = "DELETE"

  depends_on = [
    aws_iam_role_policy_attachment.ack_s3,
    aws_iam_role_policy_attachment.ack_rds,
    aws_iam_role_policy_attachment.ack_secrets,
  ]

  tags = merge(var.tags, {
    Name       = "${var.cluster_name}-ack-capability"
    Capability = "ack"
  })
}

# =============================================================================
# kro Capability
# Needs RBAC to manage Deployments, Services, ConfigMaps, and ACK CRs.
# The ClusterRoleBinding for the kro managed identity is applied separately
# via gitops (the identity ARN is available as an output after capability creation).
# =============================================================================
resource "aws_iam_role" "kro" {
  name = "${var.cluster_name}-kro-capability"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "capabilities.eks.amazonaws.com"
        }
        Action = ["sts:AssumeRole", "sts:TagSession"]
        Condition = {
          StringEquals = {
            "aws:SourceArn" = var.cluster_arn
          }
        }
      }
    ]
  })

  tags = merge(var.tags, {
    Name       = "${var.cluster_name}-kro-capability"
    Capability = "kro"
  })
}

resource "aws_eks_capability" "kro" {
  cluster_name = var.cluster_name
  type         = "KRO"
  role_arn     = aws_iam_role.kro.arn

  delete_propagation_policy = "DELETE"

  tags = merge(var.tags, {
    Name       = "${var.cluster_name}-kro-capability"
    Capability = "kro"
  })
}
