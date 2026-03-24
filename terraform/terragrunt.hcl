# Helios POC - Root Terragrunt Configuration
# Remote state and provider generation

locals {
  region      = "us-west-2"
  account_id  = get_aws_account_id()
  project     = "helios-poc"
  environment = "poc"
}

# Remote state configuration - S3 backend with DynamoDB locking
remote_state {
  backend = "s3"
  config = {
    bucket         = "helios-poc-tfstate-${local.account_id}"
    key            = "${path_relative_to_include()}/terraform.tfstate"
    region         = local.region
    encrypt        = true
    dynamodb_table = "helios-poc-tflock"
    
    # Enable state locking and consistency checking
    skip_bucket_versioning          = false
    skip_bucket_ssencryption       = false
    skip_bucket_root_access        = false
    skip_bucket_enforced_tls       = false
    skip_bucket_public_access_blocking = false
    
    # Create state bucket if it doesn't exist
    s3_bucket_tags = {
      Project     = local.project
      Environment = local.environment
      Purpose     = "terraform-state"
      ManagedBy   = "terragrunt"
    }
    
    dynamodb_table_tags = {
      Project     = local.project
      Environment = local.environment
      Purpose     = "terraform-state-lock"
      ManagedBy   = "terragrunt"
    }
  }
}

# Generate provider configuration for all modules
generate "provider" {
  path      = "provider.tf"
  if_exists = "overwrite_terragrunt"
  contents  = <<EOF
terraform {
  required_version = ">= 1.9"
  
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.37"  # 6.x GA, required for aws_eks_capability
    }
    random = {
      source  = "hashicorp/random"
      version = ">= 3.4"
    }
    tls = {
      source  = "hashicorp/tls"
      version = ">= 4.0"
    }
  }
}

provider "aws" {
  region = "${local.region}"
  
  # Default tags applied to all resources
  default_tags {
    tags = {
      Project     = "${local.project}"
      Environment = "${local.environment}"
      ManagedBy   = "terraform"
      CreatedBy   = "terragrunt"
    }
  }
}

provider "random" {}
provider "tls" {}
EOF
}

# Generate common variables for all modules
generate "common_vars" {
  path      = "common_vars.tf"
  if_exists = "overwrite_terragrunt"
  contents  = <<EOF
# Common variables available to all modules
variable "project" {
  description = "Project name"
  type        = string
  default     = "${local.project}"
}

variable "environment" {
  description = "Environment name"
  type        = string
  default     = "${local.environment}"
}

variable "region" {
  description = "AWS region"
  type        = string
  default     = "${local.region}"
}

# Common locals
locals {
  common_tags = {
    Project     = var.project
    Environment = var.environment
    ManagedBy   = "terraform"
  }
  
  name_prefix = "\${var.project}-\${var.environment}"
}
EOF
}