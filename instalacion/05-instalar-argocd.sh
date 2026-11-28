#!/usr/bin/env bash
# Paso 5. Instala Argo CD con Helm, inicia sesión y registra el proyecto, la aplicación raíz y los repositorios OCI
# (platform/runbooks/install.md, paso 6). Las aplicaciones apuntan al fork si ya corriste 01-preparar-fork.sh.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source-path=SCRIPTDIR source=lib.sh
source "$here/lib.sh"
need_cluster
cd "$VR"

grep -q "github.com/jjlloobb/" vectra-risk-gitops/apps/kind/root.yaml && \
  echo "aviso: root.yaml aún apunta al repositorio original; si instalas desde un fork, corre antes 01-preparar-fork.sh"

say "Argo CD con Helm"
helm install argo-cd platform/.charts/argo-cd/argo-cd -n argocd --create-namespace --kube-context "$KCTX" \
  -f platform/operators/argo-cd.yaml -f platform/operators/argo-cd-kind.yaml
k -n argocd rollout status deploy/argo-cd-argocd-server --timeout=300s

say "Sesión de la CLI (por port-forward)"
argocd login --username admin --password "$(k -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d)"

say "Proyecto, aplicación raíz y repositorios de charts OCI"
k apply -f vectra-risk-gitops/apps/kind/project.yaml -f vectra-risk-gitops/apps/kind/root.yaml
argocd repo add ghcr.io/kserve/charts --type helm --name kserve --enable-oci
argocd repo add docker.io/envoyproxy --type helm --name envoyproxy --enable-oci
echo "Listo. Sigue con 06-plataforma.sh."
