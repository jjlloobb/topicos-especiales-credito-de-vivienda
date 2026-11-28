#!/usr/bin/env bash
# Paso 6. Sincroniza la plataforma en el orden del operador y siembra la bóveda (platform/runbooks/install.md, pasos 7 a 9).
# Sin sincronización automática, las olas no se ordenan solas. Se puede repetir: un sync de algo ya sano no cambia nada.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source-path=SCRIPTDIR source=lib.sh
source "$here/lib.sh"
need_cluster
cd "$VR"

sync root argo-cd

say "Ola 0: operadores y CRD"
sync cert-manager trust-manager prometheus-operator-crds linkerd-crds linkerd-cni cloudnative-pg \
     external-secrets-rbac external-secrets-rbac-kind external-secrets kyverno envoy-gateway kserve-crd kserve vault

say "Ola 1: namespaces, cuotas, malla, bóveda y políticas"
sync namespaces priority-classes quotas mesh-certificates
sync readonly-agent-rbac-kind   # la cuenta de solo lectura de los agentes (U01-T17)
sync metrics-server
k get configmap linkerd-identity-trust-roots -n linkerd >/dev/null || fail "falta linkerd-identity-trust-roots: no sigas con la malla"
sync linkerd-control-plane
k wait -n vault pod/vault-0 --for=condition=Ready --timeout=300s
say "Siembra de la bóveda (genera los secretos en una instalación nueva)"
platform/kind/seed-vault.sh
sync secret-store-env secret-store network
sync verification-operator kyverno-context-rbac kyverno-policies

say "Ola 2: bases y almacén de objetos"
argocd app sync postgres
k wait -n vectra-data externalsecret --all --for=condition=Ready --timeout=300s
sync minio
argocd app wait postgres --health --timeout 900

say "Ola 3"
sync grafana-secrets

say "Ola 4: observabilidad"
sync kube-prometheus-stack pushgateway otel-collector observability-rules observability-monitors grafana-dashboards
platform/kind/seed-vault.sh grafana-token
sync grafana-config

say "Ola 5"
sync restore-drill

say "Estado"
argocd app list
echo "Listo. Sigue con 07-aplicacion.md."
