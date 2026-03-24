# Helios POC: EKS Auto Mode Platform — Build Spec

## Purpose
Scaffold and build a single-cluster EKS proof-of-concept demonstrating the 2027-ready platform stack for Foundation Finance.

## Context
Foundation Finance is a regulated fintech (NIST 800-53, SOC-2). ~20 Node.js/Python microservices. Current stack: Bitbucket Pipelines, Wazuh SIEM, New Relic, self-hosted MSSQL on EC2. This POC replaces dependency on MeridianLink DL4 and demonstrates path from legacy EC2/ECS to modern Kubernetes.

## Hard Constraints
- Single AWS account (POC/sandbox)
- Terraform + Terragrunt — all IaC. Use terraform-aws-modules/eks v21.14 with capability submodule. No CDK, no eksctl.
- EKS Auto Mode — no self-managed node groups, no Fargate profiles
- EKS Capabilities — managed ArgoCD, ACK, and kro (GA since Nov 30 2025). Use aws_eks_capability resources. Do NOT self-host.
- Gateway API — NOT legacy Ingress. Use Gateway + HTTPRoute with amazon-alb GatewayClass.
- Kyverno — deployed via ArgoCD as policy engine (only in-cluster controller we manage)
- Kubernetes 1.35 (latest EKS-supported as of March 2026)
- Region: us-west-2
- No production workloads — demo/sample apps only

## What We're Demonstrating
1. EKS Auto Mode — zero node groups, Auto Mode handles compute/networking/storage
2. Managed ArgoCD (EKS Capability) — GitOps from Git repo, managed Argo UI
3. Managed ACK (EKS Capability) — provision AWS resources (S3, RDS) from K8s manifests
4. Managed kro (EKS Capability) — compose ACK + K8s resources into "MicroserviceStack" via ResourceGraphDefinition
5. Kyverno — enforce baseline policies (resource limits, image registries, labels, no privileged)
6. Gateway API — modern K8s-native traffic routing

## Project Structure
```
helios-poc/
├── terraform/
│   ├── terragrunt.hcl                    # Root config (remote state, provider)
│   ├── env/
│   │   └── poc/
│   │       ├── env.hcl                   # Environment vars
│   │       ├── network/
│   │       │   └── terragrunt.hcl        # VPC module
│   │       ├── cluster/
│   │       │   └── terragrunt.hcl        # EKS Auto Mode cluster
│   │       ├── capabilities/
│   │       │   └── terragrunt.hcl        # EKS Capabilities (ArgoCD, ACK, kro)
│   │       └── irsa/
│   │           └── terragrunt.hcl        # Pod Identity associations
│   ├── modules/
│   │   └── eks-capabilities/
│   │       ├── main.tf
│   │       ├── variables.tf
│   │       └── outputs.tf
│   └── tests/
│       └── poc_test.go                   # Terratest integration tests
├── gitops/
│   ├── bootstrap/
│   │   ├── app-of-apps.yaml
│   │   ├── kyverno/
│   │   │   └── application.yaml
│   │   ├── policies/
│   │   │   └── application.yaml
│   │   └── gateway/
│   │       └── application.yaml
│   ├── policies/
│   │   ├── require-resource-limits.yaml
│   │   ├── restrict-image-registries.yaml
│   │   ├── require-labels.yaml
│   │   ├── disallow-privileged.yaml
│   │   └── disallow-latest-tag.yaml
│   ├── platform/
│   │   ├── namespaces.yaml
│   │   ├── gateway.yaml
│   │   └── gateway-api-crds.yaml
│   ├── ack-resources/
│   │   ├── s3-bucket.yaml
│   │   └── rds-instance.yaml
│   ├── kro/
│   │   └── microservice-stack-rgd.yaml
│   └── demo-apps/
│       ├── echo-server/
│       │   ├── deployment.yaml
│       │   ├── service.yaml
│       │   └── httproute.yaml
│       ├── microservice-instance.yaml
│       └── bad-deployment.yaml
├── scripts/
│   ├── deploy.sh
│   ├── configure-argocd.sh
│   └── validate.sh
└── README.md
```

## Phase 1: Terraform Infrastructure

### 1.1 Terragrunt Root Config (terraform/terragrunt.hcl)
Remote state in S3 with DynamoDB locking:
```hcl
remote_state {
  backend = "s3"
  config = {
    bucket         = "helios-poc-tfstate-${get_aws_account_id()}"
    key            = "${path_relative_to_include()}/terraform.tfstate"
    region         = "us-west-2"
    encrypt        = true
    dynamodb_table = "helios-poc-tflock"
  }
}

generate "provider" {
  path      = "provider.tf"
  if_exists = "overwrite_terragrunt"
  contents  = <<EOF
terraform {
  required_version = ">= 1.9"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.37"
    }
  }
}
provider "aws" {
  region = "${local.region}"
  default_tags {
    tags = {
      Project     = "helios-poc"
      Environment = "poc"
      ManagedBy   = "terraform"
    }
  }
}
EOF
}
```

### 1.2 Network (env/poc/network/terragrunt.hcl)
Use terraform-aws-modules/vpc/aws v5.x:
- VPC CIDR: 10.42.0.0/16
- 3 AZs, public + private subnets, private with NAT egress
- Single NAT Gateway (cost optimization)
- VPC Flow Logs to CloudWatch
- Tag subnets for EKS Auto Mode: public `kubernetes.io/role/elb = 1`, private `kubernetes.io/role/internal-elb = 1`
- VPC Endpoints: ECR (ecr.api, ecr.dkr), S3 (gateway), STS, SSM
- DNS: enable_dns_hostnames = true, enable_dns_support = true

### 1.3 Cluster (env/poc/cluster/terragrunt.hcl)
Use terraform-aws-modules/eks/aws v21.14:
```hcl
module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "~> 21.14"

  cluster_name    = "helios-poc"
  cluster_version = "1.35"

  compute_config = {
    enabled    = true
    node_pools = ["system", "general-purpose"]
    node_role_arn = module.eks.auto_mode_node_iam_role_arn
  }

  cluster_addons = {} # Auto Mode handles everything

  storage_config = {
    block_storage = { enabled = true }
  }

  vpc_id     = dependency.network.outputs.vpc_id
  subnet_ids = dependency.network.outputs.private_subnets

  authentication_mode                      = "API"
  enable_cluster_creator_admin_permissions = true

  cluster_enabled_log_types = ["api", "audit", "authenticator", "controllerManager", "scheduler"]

  cluster_encryption_config = {
    resources        = ["secrets"]
    provider_key_arn = aws_kms_key.eks.arn
  }

  cluster_endpoint_public_access  = true
  cluster_endpoint_private_access = true
}
```

Critical: Do NOT add VPC CNI, EBS CSI, CoreDNS, kube-proxy, or ALB Controller as addons. Auto Mode manages these. Installing them will conflict.

### 1.4 Capabilities IAM (env/poc/capabilities/terragrunt.hcl)
NOTE: `aws_eks_capability` resource does NOT exist in the Terraform AWS provider yet (open issue #45324).
Terraform creates only the IAM roles. Actual capability creation is handled by `scripts/deploy.sh` via AWS CLI (`aws eks create-capability`).

IAM roles needed:
- ArgoCD capability role (trust: capabilities.eks.amazonaws.com)
- ACK capability role (trust: capabilities.eks.amazonaws.com) + AmazonS3FullAccess, AmazonRDSFullAccess, SecretsManager scoped
- kro capability role (trust: capabilities.eks.amazonaws.com)

Capabilities take 5-10 min to become ACTIVE. Deploy script must poll.

### 1.5 Terratest (tests/poc_test.go)
Go integration tests:
- terraform plan succeeds
- After apply: cluster ACTIVE, capabilities ACTIVE
- kubeconfig works, kubectl get nodes succeeds
- KMS key attached
- Clean destroy

## Phase 2: GitOps Bootstrap

### 2.1 ArgoCD Repo Registration (scripts/configure-argocd.sh)
After ArgoCD capability active: fetch endpoint, register git repo, apply App-of-Apps.

### 2.2 App-of-Apps (gitops/bootstrap/app-of-apps.yaml)
Points to gitops/bootstrap/, auto-syncs. Bootstraps kyverno, policies, gateway.

### 2.3 All ArgoCD Applications use:
```yaml
syncPolicy:
  automated:
    prune: true
    selfHeal: true
  syncOptions:
    - CreateNamespace=true
    - ServerSideApply=true
```

### 2.4 Kyverno via ArgoCD
Helm chart v3.7.1, single replica per controller (POC), Replace=true for CRDs.

## Phase 3: Gateway API

### 3.1 Gateway API CRDs — install official CRDs if Auto Mode doesn't bundle them
### 3.2 Gateway Resource (gitops/platform/gateway.yaml)
- gatewayClassName: amazon-alb
- Listeners: HTTP (80), HTTPS (443)
- allowedRoutes from All namespaces
- internet-facing ALB annotation

### 3.3 HTTPRoute for demo (gitops/demo-apps/echo-server/httproute.yaml)
- parentRefs: helios-gateway in platform namespace
- PathPrefix /echo and /health → echo-service:80

## Phase 4: Kyverno Policies

All ClusterPolicy with validationFailureAction: Enforce. Exclude kube-system, kyverno, argocd namespaces.

1. require-resource-limits.yaml — CPU/memory requests+limits required. NIST SC-6.
2. restrict-image-registries.yaml — ECR + approved public registries only. NIST CM-7.
3. require-labels.yaml — app.kubernetes.io/name, part-of, managed-by on Deployments. NIST CM-8.
4. disallow-privileged.yaml — Block privileged, hostPID, hostNetwork, hostIPC. NIST AC-6.
5. disallow-latest-tag.yaml — Block :latest tags. NIST CM-3.

Write COMPLETE, FUNCTIONAL YAML. No stubs.

## Phase 5: ACK Resources

### 5.1 S3 Bucket — versioning, KMS encryption, public access block, tags
### 5.2 RDS PostgreSQL — db.t4g.micro, PostgreSQL 16, private subnets, encrypted, deletionProtection: false

## Phase 6: kro ResourceGraphDefinition

MicroserviceStack composing: Namespace, Deployment (with resource limits), Service, ConfigMap, S3 Bucket, HTTPRoute.

Schema: name, image, replicas (default 2), port (default 8080), pathPrefix (default "/"), environment (default "poc")
Status: bucketName, serviceEndpoint

Demo instance: echo-service, 2 replicas, port 8080, /echo path

Write the COMPLETE ResourceGraphDefinition YAML as specified in the build prompt.

## Phase 7: Demo Apps

### 7.1 Echo Server — deployment + service + httproute. Resource limits, required labels. Use hashicorp/http-echo or similar public image.
### 7.2 bad-deployment.yaml — intentional violations: no limits, :latest tag, missing labels, hostNetwork: true

## Phase 8: Scripts

### deploy.sh — Full orchestration: terragrunt apply → kubeconfig → wait for capabilities → Gateway API CRDs → configure ArgoCD → wait for sync → validate
### configure-argocd.sh — Register git repo, apply app-of-apps
### validate.sh — Smoke tests as specified (cluster health, capabilities, ArgoCD sync, Kyverno, ACK resources, kro, Gateway API curl test)

## README.md
Prerequisites, env vars, deployment steps, architecture diagram (Mermaid), teardown steps, "What to Show in the Demo" presenter script.

## Environment Variables
```bash
export AWS_ACCOUNT_ID="123456789012"
export AWS_REGION="us-west-2"
export CLUSTER_NAME="helios-poc"
export GIT_REPO_URL="https://github.com/<org>/helios-poc.git"
```

## What NOT to Do
- No CDK/eksctl
- No Karpenter/VPC CNI/EBS CSI/CoreDNS/ALB Controller addons
- No self-hosted ArgoCD/ACK/kro
- No aws-auth ConfigMap (use API mode)
- No IRSA (use Pod Identity)
- No legacy Ingress (use Gateway API)
- No Fargate/managed node groups
- No Helm for ACK/kro

## Quality Requirements
- Pin module versions explicitly
- terraform fmt + validate clean
- for_each over count
- Proper variable descriptions, type constraints, validation blocks
- Sensitive outputs marked sensitive = true
- All K8s manifests valid and complete
- set -euo pipefail in all scripts
- Idempotent — running deploy twice must not fail
- Comments explain WHY, reference NIST controls
- NO stubs or placeholders — every file complete and functional
