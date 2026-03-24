#!/usr/bin/env bash
set -euo pipefail

# Helios POC — Smoke Tests
# Validates the full platform deployment.

: "${CLUSTER_NAME:=helios-poc}"
: "${AWS_REGION:=us-west-2}"

PASS=0
FAIL=0

check() {
  local name="$1"
  shift
  echo -n "  $name... "
  if "$@" >/dev/null 2>&1; then
    echo "✅ PASS"
    ((PASS++))
  else
    echo "❌ FAIL"
    ((FAIL++))
  fi
}

echo "============================================"
echo "  Helios POC — Validation Suite"
echo "============================================"

# === Cluster Health ===
echo ""
echo "=== Cluster Health ==="
check "Cluster reachable" kubectl cluster-info
check "Nodes ready" kubectl get nodes -o jsonpath='{.items[0].status.conditions[?(@.type=="Ready")].status}' | grep -q True

echo ""
echo "=== EKS Capabilities ==="
for cap in argocd ack kro; do
  check "$cap capability ACTIVE" bash -c "
    status=\$(aws eks describe-capability \
      --cluster-name $CLUSTER_NAME \
      --capability-name $cap \
      --region $AWS_REGION \
      --query 'capability.status' \
      --output text 2>/dev/null)
    [[ \"\$status\" == 'ACTIVE' ]]
  "
done

echo ""
echo "=== ArgoCD ==="
check "ArgoCD pods running" kubectl get pods -n argocd -l app.kubernetes.io/name=argocd-server -o jsonpath='{.items[0].status.phase}' | grep -q Running
check "App-of-Apps exists" kubectl get application bootstrap -n argocd

echo ""
echo "=== Kyverno ==="
check "Kyverno pods running" kubectl get pods -n kyverno -l app.kubernetes.io/component=admission-controller -o jsonpath='{.items[0].status.phase}' | grep -q Running
check "Policies exist" bash -c "[[ \$(kubectl get clusterpolicies --no-headers 2>/dev/null | wc -l) -ge 5 ]]"

echo ""
echo "=== Policy Enforcement ==="
check "Bad deployment rejected" bash -c "
  ! kubectl apply -f $(dirname "$0")/../gitops/demo-apps/bad-deployment.yaml 2>&1 | grep -q 'created'
"

echo ""
echo "=== ACK Resources ==="
check "S3 bucket exists" bash -c "
  aws s3 ls 2>/dev/null | grep -q helios-poc
"
check "RDS instance exists" bash -c "
  aws rds describe-db-instances \
    --query 'DBInstances[?DBInstanceIdentifier==\`helios-poc-demo-db\`].DBInstanceStatus' \
    --output text 2>/dev/null | grep -qE '(available|creating|backing-up)'
"

echo ""
echo "=== kro Composition ==="
check "MicroserviceStack CRD exists" kubectl get crd microservicestacks.kro.run
check "MicroserviceStack instance" kubectl get microservicestack echo-service 2>/dev/null || true

echo ""
echo "=== Gateway API ==="
check "Gateway exists" kubectl get gateway helios-gateway -n platform
check "HTTPRoute exists" kubectl get httproute -n demo

# Test Gateway endpoint
GATEWAY_URL=$(kubectl get gateway helios-gateway -n platform \
  -o jsonpath='{.status.addresses[0].value}' 2>/dev/null || echo "")

if [[ -n "$GATEWAY_URL" ]]; then
  echo ""
  echo "  Gateway URL: $GATEWAY_URL"
  check "Echo server responds" curl -sf "http://$GATEWAY_URL/echo" --max-time 10
else
  echo ""
  echo "  ⚠️  Gateway URL not yet assigned (ALB provisioning may take a few minutes)"
  ((FAIL++))
fi

echo ""
echo "============================================"
echo "  Results: $PASS passed, $FAIL failed"
echo "============================================"

if [[ $FAIL -gt 0 ]]; then
  echo "  ⚠️  Some checks failed. Review output above."
  exit 1
else
  echo "  ✅ ALL CHECKS PASSED"
  exit 0
fi
