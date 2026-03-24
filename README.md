# Helios POC — EKS Auto Mode Platform

A proof-of-concept demonstrating the 2027-ready Kubernetes platform stack for Foundation Finance.

## Architecture

```mermaid
graph TB
    subgraph "AWS Account (POC)"
        subgraph "VPC 10.42.0.0/16"
            subgraph "EKS Auto Mode Cluster (K8s 1.35)"
                direction TB
                
                subgraph "EKS Capabilities (AWS-managed)"
                    ARGOCD[ArgoCD<br/>GitOps Engine]
                    ACK[ACK<br/>AWS Controllers for K8s]
                    KRO[kro<br/>Resource Orchestrator]
                end
                
                subgraph "In-Cluster (self-managed)"
                    KYVERNO[Kyverno<br/>Policy Engine]
                end
                
                subgraph "Platform Namespace"
                    GW[Gateway<br/>amazon-alb class]
                end
                
                subgraph "Demo Namespace"
                    ECHO[Echo Server]
                    HR[HTTPRoute /echo]
                end
                
                subgraph "kro-composed"
                    MS[MicroserviceStack<br/>11 lines of YAML →<br/>NS + Deploy + Svc +<br/>ConfigMap + HTTPRoute + S3]
                end
            end
            
            subgraph "AWS Resources (via ACK)"
                S3[S3 Bucket<br/>KMS encrypted]
                RDS[RDS PostgreSQL<br/>db.t4g.micro]
            end
            
            NAT[NAT Gateway]
            VPCE[VPC Endpoints<br/>ECR, S3, STS, SSM]
        end
        
        KMS[KMS Key<br/>Secrets Encryption]
        ALB[Application Load Balancer<br/>Gateway API]
    end
    
    GIT[Git Repository] --> ARGOCD
    ARGOCD --> KYVERNO
    ARGOCD --> ECHO
    ACK --> S3
    ACK --> RDS
    KRO --> MS
    GW --> ALB
    HR --> GW
    ALB --> |/echo| ECHO
```

## Prerequisites

- AWS CLI v2 configured with appropriate credentials
- Terraform >= 1.9
- Terragrunt >= 0.68
- kubectl
- Git

## Environment Variables

```bash
export AWS_ACCOUNT_ID="123456789012"   # Your AWS account ID
export AWS_REGION="us-west-2"          # Deployment region
export CLUSTER_NAME="helios-poc"       # EKS cluster name
export GIT_REPO_URL="https://github.com/<org>/helios-poc.git"  # GitOps source
```

## Quick Start

```bash
# 1. Clone and configure
git clone $GIT_REPO_URL && cd helios-poc

# 2. Deploy everything (~15 minutes)
./scripts/deploy.sh

# 3. Validate
./scripts/validate.sh
```

## Deployment Phases

| Phase | What | How | Time |
|-------|------|-----|------|
| 1 | Infrastructure (VPC, EKS, IAM) | `terragrunt run-all apply` | ~10 min |
| 2 | kubeconfig | `aws eks update-kubeconfig` | <1 min |
| 3 | EKS Capabilities (ArgoCD, ACK, kro) | `aws eks create-capability` (CLI) | 5-10 min |
| 4 | Gateway API CRDs | `kubectl apply` | <1 min |
| 5 | ArgoCD Bootstrap | App-of-Apps | <1 min |
| 6 | Sync Wait | ArgoCD syncs everything | ~2 min |
| 7 | Validation | Smoke tests | <1 min |

> **Note**: EKS Capabilities are created via AWS CLI, not Terraform. The `aws_eks_capability` Terraform resource [does not exist yet](https://github.com/hashicorp/terraform-provider-aws/issues/45324). Terraform manages the IAM roles only.

## What We're Demonstrating

### 1. EKS Auto Mode
Zero node groups. Auto Mode manages compute, networking (VPC CNI), storage (EBS CSI), load balancing (ALB Controller), CoreDNS, and kube-proxy.

### 2. Managed ArgoCD (EKS Capability)
GitOps engine operated by AWS. Syncs from this repo's `gitops/` directory. Zero maintenance.

### 3. Managed ACK (EKS Capability)
Provision real AWS resources from Kubernetes manifests:
- `kubectl apply` an S3 Bucket CR → real S3 bucket appears in AWS console
- `kubectl apply` an RDS CR → real PostgreSQL instance

### 4. kro ResourceGraphDefinition
The centerpiece. Composes a "MicroserviceStack" — a developer writes 11 lines of YAML:
```yaml
apiVersion: kro.run/v1alpha1
kind: MicroserviceStack
metadata:
  name: echo-service
spec:
  name: echo-service
  image: hashicorp/http-echo:v0.2.3
  replicas: 2
  port: 8080
  pathPrefix: /echo
```
...and gets a Namespace, Deployment, Service, ConfigMap, HTTPRoute, and encrypted S3 Bucket.

### 5. Kyverno Policy Enforcement
Five policies mapped to NIST controls, all in `Enforce` mode:

| Policy | NIST Control | What It Blocks |
|--------|-------------|----------------|
| require-resource-limits | SC-6 | Containers without CPU/memory limits |
| restrict-image-registries | CM-7 | Images from unapproved registries |
| require-labels | CM-8 | Deployments missing standard labels |
| disallow-privileged | AC-6 | Privileged containers, hostNetwork |
| disallow-latest-tag | CM-3 | Mutable `:latest` image tags |

### 6. Gateway API
Modern replacement for Ingress. Platform team owns the Gateway, developers own their HTTPRoutes.

## Demo Script

```bash
# 1. Show the cluster — Auto Mode, no node groups
kubectl get nodes
aws eks describe-cluster --name helios-poc --query 'cluster.computeConfig'

# 2. Show ArgoCD UI — all applications synced
kubectl port-forward svc/argocd-server -n argocd 8443:443
# Open https://localhost:8443

# 3. Show MicroserviceStack — developer writes 11 lines, gets everything
cat gitops/demo-apps/microservice-instance.yaml
kubectl get microservicestack
kubectl get all -n echo-service

# 4. Show Gateway API — curl the ALB
GATEWAY=$(kubectl get gateway helios-gateway -n platform -o jsonpath='{.status.addresses[0].value}')
curl http://$GATEWAY/echo

# 5. Show policy enforcement — Kyverno blocks bad deployment
kubectl apply -f gitops/demo-apps/bad-deployment.yaml  # REJECTED
kubectl apply -f gitops/demo-apps/echo-server/deployment.yaml  # ACCEPTED

# 6. Show ACK — AWS resources created from K8s
kubectl get bucket -n demo
aws s3 ls | grep helios
kubectl get dbinstance -n demo
aws rds describe-db-instances --query 'DBInstances[?DBInstanceIdentifier==`helios-poc-demo-db`]'
```

## Teardown

```bash
# 1. Delete capabilities first
for cap in argocd ack kro; do
  aws eks delete-capability \
    --cluster-name helios-poc \
    --capability-name "$cap" \
    --region us-west-2
done

# 2. Wait for capabilities to be deleted
for cap in argocd ack kro; do
  echo -n "Waiting for $cap deletion..."
  while aws eks describe-capability --cluster-name helios-poc --capability-name "$cap" --region us-west-2 2>/dev/null; do
    sleep 15
  done
  echo " done"
done

# 3. Destroy infrastructure
cd terraform/env/poc
terragrunt run-all destroy --terragrunt-non-interactive

# 4. Clean up state bucket (optional)
aws s3 rb "s3://helios-poc-tfstate-${AWS_ACCOUNT_ID}" --force
aws dynamodb delete-table --table-name helios-poc-tflock
```

## Project Structure

```
helios-poc/
├── terraform/                    # Infrastructure as Code
│   ├── terragrunt.hcl            # Root config (remote state, providers)
│   ├── env/poc/                  # POC environment
│   │   ├── env.hcl               # Environment variables
│   │   ├── network/              # VPC, subnets, NAT, VPC endpoints
│   │   ├── cluster/              # EKS Auto Mode cluster + KMS
│   │   └── capabilities/         # IAM roles for capabilities
│   └── modules/eks-capabilities/ # Reusable capability IAM module
├── gitops/                       # ArgoCD syncs from here
│   ├── bootstrap/                # App-of-Apps + component applications
│   ├── policies/                 # Kyverno ClusterPolicies (NIST-mapped)
│   ├── platform/                 # Gateway, namespaces
│   ├── ack-resources/            # ACK CRs (S3 bucket, RDS)
│   ├── kro/                      # ResourceGraphDefinitions
│   └── demo-apps/                # Echo server, kro instance, bad deploy
├── scripts/                      # Deployment automation
│   ├── deploy.sh                 # Full orchestration
│   ├── configure-argocd.sh       # ArgoCD repo + App-of-Apps setup
│   └── validate.sh               # Smoke tests
└── README.md
```

## Compliance Mapping

| NIST Control | Implementation |
|-------------|----------------|
| AC-6 (Least Privilege) | Kyverno: disallow-privileged, IAM scoped roles |
| AU-2 (Audit Events) | EKS control plane logging (all 5 types) |
| CM-3 (Change Control) | Kyverno: disallow-latest-tag, GitOps |
| CM-7 (Least Functionality) | Kyverno: restrict-image-registries |
| CM-8 (Component Inventory) | Kyverno: require-labels |
| SC-6 (Resource Availability) | Kyverno: require-resource-limits |
| SC-7 (Boundary Protection) | VPC, private subnets, security groups |
| SC-12 (Key Management) | KMS key rotation enabled |
| SC-28 (Data at Rest) | KMS encryption for secrets, S3, RDS |

## Version Matrix

| Component | Version | Notes |
|-----------|---------|-------|
| EKS Kubernetes | 1.35 | Latest EKS-supported (Jan 2026) |
| AWS Provider | ~> 6.37 | 6.x GA |
| EKS Module | 21.14.0 | terraform-aws-modules/eks/aws |
| VPC Module | 5.15.0 | terraform-aws-modules/vpc/aws |
| Kyverno | 3.4.3 | Helm chart |
| Gateway API | v1.4.1 | Standard install CRDs |
| Terraform | >= 1.9 | |
| Terragrunt | >= 0.68 | |
