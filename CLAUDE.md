# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

Helios POC is a production-pattern Kubernetes platform proof-of-concept for Foundation Finance (regulated fintech). It deploys AWS EKS Auto Mode with GitOps (ArgoCD), policy enforcement (Kyverno), AWS resource management (ACK), and resource composition (kro), targeting NIST 800-53 / SOC-2 compliance.

## Common Commands

### Infrastructure (Terraform/Terragrunt)

```bash
# Deploy full stack (orchestrates everything)
export AWS_ACCOUNT_ID="123456789012"
export AWS_REGION="us-west-2"
export CLUSTER_NAME="helios-poc"
export GIT_REPO_URL="https://github.com/<org>/helios-poc.git"
./scripts/deploy.sh

# Individual terraform layers (run in order)
cd terraform/env/poc/network && terragrunt apply
cd terraform/env/poc/cluster && terragrunt apply    # ~15 min
cd terraform/env/poc/capabilities && terragrunt apply

# Teardown (reverse order)
cd terraform/env/poc/capabilities && terragrunt destroy -auto-approve
cd terraform/env/poc/cluster && terragrunt destroy -auto-approve
cd terraform/env/poc/network && terragrunt destroy -auto-approve

# Format and validate
terraform fmt -recursive terraform/
terraform validate
```

### Kubernetes

```bash
aws eks update-kubeconfig --name helios-poc --region us-west-2

# Verify cluster state
kubectl get nodes
kubectl get applications -n argocd
kubectl get clusterpolicies
kubectl get gateways -n platform
kubectl get buckets -n ack-resources
kubectl get dbinstances -n ack-resources
```

### Integration Tests (Terratest)

```bash
cd terraform/tests
go test -v -timeout 30m poc_test.go
```

### Validation

```bash
./scripts/validate.sh  # Full smoke test suite (cluster, capabilities, policies, apps, HTTP)
```

## Architecture

### Layer Stack

```
Developer → gitops/ (Git) → ArgoCD (managed EKS capability) → Kubernetes
```

1. **Infrastructure (terraform/)**: VPC → EKS Auto Mode cluster → IAM capability roles
2. **EKS Capabilities**: ArgoCD, ACK, kro are managed capabilities (not self-hosted Helm)
3. **GitOps (gitops/)**: ArgoCD App-of-Apps pattern drives all K8s resource creation
4. **Platform**: Kyverno policies, Gateway API (ALB), namespaces
5. **Workloads**: Demo echo server, kro MicroserviceStack instances
6. **AWS Resources**: S3 buckets and RDS instances provisioned via ACK

### GitOps Bootstrap Flow

```
gitops/bootstrap/app-of-apps.yaml (root)
├── kyverno/application.yaml    → Helm chart v3.4.3
├── policies/application.yaml   → gitops/policies/ (Kyverno ClusterPolicies)
└── gateway/application.yaml    → gitops/platform/ (ALB Gateway, namespaces)
```

All ArgoCD apps use `automated.prune: true`, `automated.selfHeal: true`, and `ServerSideApply: true`.

### Key Design Decisions

- **EKS Auto Mode**: No node groups or managed node groups; compute scaling is fully automated
- **Pod Identity** (not IRSA): IAM permissions use newer Pod Identity associations
- **API auth mode** (not aws-auth ConfigMap): Modern cluster access management
- **Gateway API** (not Ingress): `amazon-alb` GatewayClass for all HTTP routing
- **Capabilities over self-hosted**: ArgoCD, ACK, kro are EKS-managed via `aws_eks_capability` Terraform resources (AWS provider `~> 6.37`, requires >= 5.82); not deployed via Helm
- **VPC Endpoints**: ECR, S3, STS, SSM endpoints keep traffic off NAT Gateway

### Terraform Module Structure

- `terraform/terragrunt.hcl`: Root config — S3 remote state, provider generation, common tags
- `terraform/env/poc/env.hcl`: POC environment variables (cluster name, VPC CIDRs, node pools)
- `terraform/env/poc/network/`: VPC module + VPC endpoints (`vpc-endpoints.tf`)
- `terraform/env/poc/cluster/`: EKS module with Auto Mode, KMS encryption, logging
- `terraform/env/poc/capabilities/`: IAM roles for ArgoCD/ACK/kro capabilities
- `terraform/modules/eks-capabilities/`: Reusable capability IAM role module

### Kyverno Policies (all `Enforce` mode)

Located in `gitops/policies/`. All policies exclude `kube-system`, `kyverno`, `argocd`, `ack-system`, `kro`:

| Policy | NIST Control |
|--------|-------------|
| require-resource-limits | SC-6 |
| restrict-image-registries | CM-7 |
| require-labels | CM-8 |
| disallow-privileged | AC-6 |
| disallow-latest-tag | CM-3 |

`gitops/demo-apps/bad-deployment.yaml` intentionally violates all 5 policies (used for demo/testing).

### kro ResourceGraphDefinition

`gitops/kro/microservice-stack-rgd.yaml` defines a `MicroserviceStack` abstraction that composes: Namespace, Deployment, Service, ConfigMap, S3 Bucket (ACK), and HTTPRoute from a single spec (name, image, replicas, port, pathPrefix, environment).

## Environment Details

- **AWS Region**: us-west-2
- **Cluster**: `helios-poc`, Kubernetes 1.35
- **VPC CIDR**: `10.42.0.0/16` (3 AZs), private/public/database subnet tiers
- **Terraform**: ~1.9, Terragrunt ~0.67
- **Module pins**: VPC `5.15.0`, EKS `21.15.0`, Kyverno `3.7.1`
