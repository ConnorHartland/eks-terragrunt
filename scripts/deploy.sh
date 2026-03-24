#!/usr/bin/env bash
set -euo pipefail

# Helios POC — Full Deployment Orchestration
# Deploys infrastructure (including EKS capabilities via Terraform), then configures GitOps.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"

# Required environment variables
: "${AWS_ACCOUNT_ID:?Set AWS_ACCOUNT_ID}"
: "${AWS_REGION:=us-west-2}"
: "${CLUSTER_NAME:=helios-poc}"
: "${GIT_REPO_URL:?Set GIT_REPO_URL}"

echo "============================================"
echo "  Helios POC — Full Platform Deployment"
echo "============================================"
echo "Account:  $AWS_ACCOUNT_ID"
echo "Region:   $AWS_REGION"
echo "Cluster:  $CLUSTER_NAME"
echo "Repo:     $GIT_REPO_URL"
echo "============================================"

# =============================================================================
# Phase 1: Terraform Infrastructure
# Provisions VPC, EKS cluster, IAM roles, and EKS capabilities (ArgoCD/ACK/kro).
# aws_eks_capability resources block until ACTIVE — expect ~15 min total.
# =============================================================================
echo ""
echo ">>> Phase 1: Terraform Infrastructure"
echo ""

cd "$PROJECT_DIR/terraform/env/poc"
terragrunt run-all apply --terragrunt-non-interactive

# =============================================================================
# Phase 2: Update kubeconfig
# =============================================================================
echo ""
echo ">>> Phase 2: Updating kubeconfig"
echo ""

aws eks update-kubeconfig \
  --name "$CLUSTER_NAME" \
  --region "$AWS_REGION" \
  --alias "$CLUSTER_NAME"

echo "kubeconfig updated. Testing connectivity..."
kubectl cluster-info

# =============================================================================
# Phase 3: Guard — verify capabilities are ACTIVE before proceeding
# Terraform's aws_eks_capability resource waits for creation, but the provider
# may return before the capability reaches ACTIVE. This guard ensures ArgoCD
# and ACK are ready to receive workloads before we bootstrap GitOps.
# =============================================================================
echo ""
echo ">>> Phase 3: Verifying EKS Capabilities are ACTIVE"
echo ""

for cap in argocd ack kro; do
  echo -n "  $cap: "
  attempts=0
  while true; do
    status=$(aws eks describe-capability \
      --cluster-name "$CLUSTER_NAME" \
      --capability-name "$cap" \
      --region "$AWS_REGION" \
      --query 'capability.status' \
      --output text 2>/dev/null || echo "UNKNOWN")
    if [[ "$status" == "ACTIVE" ]]; then
      echo "ACTIVE"
      break
    fi
    attempts=$((attempts + 1))
    if [[ $attempts -ge 20 ]]; then
      echo ""
      echo "ERROR: $cap capability did not reach ACTIVE after 10 min. Check AWS console."
      exit 1
    fi
    echo -n "."
    sleep 30
  done
done

# =============================================================================
# Phase 4: Install Gateway API CRDs
# EKS Auto Mode does not bundle Gateway API CRDs. Install the standard channel.
# =============================================================================
echo ""
echo ">>> Phase 4: Installing Gateway API CRDs (v1.2.1)"
echo ""

kubectl apply -f https://github.com/kubernetes-sigs/gateway-api/releases/download/v1.2.1/standard-install.yaml
echo "Gateway API CRDs installed."

# =============================================================================
# Phase 5: Configure ArgoCD and Bootstrap GitOps
# =============================================================================
echo ""
echo ">>> Phase 5: Configuring ArgoCD"
echo ""

"$SCRIPT_DIR/configure-argocd.sh"

# =============================================================================
# Phase 6: Wait for ArgoCD initial sync
# =============================================================================
echo ""
echo ">>> Phase 6: Waiting for ArgoCD initial sync (2 min)"
echo ""

sleep 120

# =============================================================================
# Phase 7: Validate
# =============================================================================
echo ""
echo ">>> Phase 7: Running validation"
echo ""

"$SCRIPT_DIR/validate.sh"

echo ""
echo "============================================"
echo "  Helios POC — Deployment Complete!"
echo "============================================"
echo ""
echo "Next steps:"
echo "  1. Open ArgoCD UI (get URL from capability)"
echo "  2. Demo the MicroserviceStack: kubectl apply -f gitops/demo-apps/microservice-instance.yaml"
echo "  3. Demo policy enforcement: kubectl apply -f gitops/demo-apps/bad-deployment.yaml"
echo "  4. curl the Gateway endpoint: kubectl get gateway -n platform"
echo ""
