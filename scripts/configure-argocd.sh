#!/usr/bin/env bash
set -euo pipefail

# Configure ArgoCD — register the Git repository and create the App-of-Apps

: "${CLUSTER_NAME:=helios-poc}"
: "${AWS_REGION:=us-west-2}"
: "${GIT_REPO_URL:?Set GIT_REPO_URL}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"

echo "Configuring ArgoCD..."

# Get ArgoCD server endpoint from the capability
ARGOCD_NS="argocd"

# Wait for ArgoCD server pod to be ready
echo "Waiting for ArgoCD server to be ready..."
kubectl wait --for=condition=ready pod \
  -l app.kubernetes.io/name=argocd-server \
  -n "$ARGOCD_NS" \
  --timeout=300s 2>/dev/null || {
    echo "ArgoCD server not ready yet, waiting 60s..."
    sleep 60
    kubectl wait --for=condition=ready pod \
      -l app.kubernetes.io/name=argocd-server \
      -n "$ARGOCD_NS" \
      --timeout=300s
  }

# Get the initial admin password (managed ArgoCD stores it in a secret)
echo "Retrieving ArgoCD admin credentials..."
ARGOCD_PASSWORD=$(kubectl -n "$ARGOCD_NS" get secret argocd-initial-admin-secret \
  -o jsonpath="{.data.password}" 2>/dev/null | base64 -d || echo "")

if [[ -z "$ARGOCD_PASSWORD" ]]; then
  echo "WARNING: Could not retrieve ArgoCD admin password."
  echo "Managed ArgoCD may use a different auth mechanism."
  echo "Proceeding with kubectl-based configuration..."
fi

# Apply the App-of-Apps directly via kubectl
# This bootstraps the entire GitOps tree without needing argocd CLI
echo "Applying App-of-Apps..."

# Substitute GIT_REPO_URL in the app-of-apps manifest
sed "s|\${GIT_REPO_URL}|${GIT_REPO_URL}|g" \
  "$PROJECT_DIR/gitops/bootstrap/app-of-apps.yaml" | kubectl apply -f -

# Substitute in policy application
sed "s|\${GIT_REPO_URL}|${GIT_REPO_URL}|g" \
  "$PROJECT_DIR/gitops/bootstrap/policies/application.yaml" | kubectl apply -f -

# Substitute in gateway application
sed "s|\${GIT_REPO_URL}|${GIT_REPO_URL}|g" \
  "$PROJECT_DIR/gitops/bootstrap/gateway/application.yaml" | kubectl apply -f -

echo "ArgoCD configured. App-of-Apps applied."
echo ""
echo "ArgoCD UI: kubectl port-forward svc/argocd-server -n $ARGOCD_NS 8443:443"
echo "Username: admin"
if [[ -n "$ARGOCD_PASSWORD" ]]; then
  echo "Password: (retrieved from secret)"
else
  echo "Password: check managed ArgoCD documentation"
fi
