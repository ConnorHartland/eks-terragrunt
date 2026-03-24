# Helios POC - Environment Configuration
# Environment-specific variables for the POC environment

locals {
  # Environment identification
  environment = "poc"
  region      = "us-west-2"
  
  # EKS cluster configuration
  cluster_name    = "helios-poc"
  cluster_version = "1.35"
  
  # Networking configuration  
  vpc_cidr = "10.42.0.0/16"
  
  # Availability zones for multi-AZ deployment
  azs = ["us-west-2a", "us-west-2b", "us-west-2c"]
  
  # Subnet CIDR blocks
  private_subnets = ["10.42.1.0/24", "10.42.2.0/24", "10.42.3.0/24"]
  public_subnets  = ["10.42.101.0/24", "10.42.102.0/24", "10.42.103.0/24"]
  
  # Database subnets (for RDS)
  database_subnets = ["10.42.201.0/24", "10.42.202.0/24", "10.42.203.0/24"]
  
  # Cost optimization settings (POC only)
  single_nat_gateway = true  # Production would be false for HA
  
  # EKS Auto Mode configuration
  auto_mode_node_pools = ["system", "general-purpose"]
  
  # Capabilities to enable
  eks_capabilities = {
    argocd = {
      enabled   = true
      namespace = "argocd"
    }
    ack = {
      enabled = true
      s3_enabled     = true
      rds_enabled    = true
      secrets_enabled = true
    }
    kro = {
      enabled = true
    }
  }
  
  # Pod Identity associations
  pod_identity_associations = {
    # ACK S3 controller
    ack_s3 = {
      namespace      = "ack-s3-controller"
      service_account = "ack-s3-controller"
      role_name      = "ack-s3-controller"
    }
    # ACK RDS controller  
    ack_rds = {
      namespace      = "ack-rds-controller"
      service_account = "ack-rds-controller"
      role_name      = "ack-rds-controller"
    }
  }
  
  # Security settings
  cluster_endpoint_public_access = true   # Production would be false
  cluster_endpoint_private_access = true
  
  # Logging configuration (NIST AU-2 requirement)
  cluster_enabled_log_types = ["api", "audit", "authenticator", "controllerManager", "scheduler"]
  
  # KMS encryption (NIST SC-28 requirement)
  enable_kms_encryption = true
  kms_key_deletion_window = 7  # POC - production would be 30
  
  # VPC Flow Logs (audit requirement)
  enable_flow_logs = true
  flow_logs_retention_days = 14  # POC - production would be 90+
  
  # Tags applied to all resources
  tags = {
    Project       = "helios-poc"
    Environment   = "poc"
    ManagedBy     = "terraform"
    Purpose       = "eks-auto-mode-demo"
    Compliance    = "nist-800-53"
    CostCenter    = "platform-engineering"
    Owner         = "devops-team"
    Backup        = "none"  # POC only
    Monitoring    = "basic"  # POC only
  }
}