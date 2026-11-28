#!/usr/bin/env bash
# Funciones comunes de los guiones de instalación. Se carga con `source instalacion/lib.sh`; no se ejecuta solo.
# Tras cargarla quedan disponibles: `sync` (sincroniza y espera aplicaciones de Argo CD, como en install.md §7),
# `k` (kubectl con el contexto del clúster) y las variables REPO, VR y KCTX.

# shellcheck disable=SC2034  # las variables las usan los guiones que cargan este archivo
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VR="$REPO/vectra-risk"
KCTX="kind-vectra"
export ARGOCD_OPTS="${ARGOCD_OPTS:---port-forward --port-forward-namespace argocd --kube-context $KCTX}"
export PATH="$VR/platform/.tools/bin:$PATH"

say() { printf '\n== %s\n' "$*"; }
fail() { printf '\nERROR: %s\n' "$*" >&2; exit 1; }
k() { kubectl --context "$KCTX" "$@"; }

need_cluster() {
  kind get clusters 2>/dev/null | grep -qx vectra || fail "no existe el clúster «vectra»: corre antes 03-crear-cluster.sh"
}

# Sincroniza cada aplicación y espera a que esté sana (platform/runbooks/install.md, paso 7).
# `argocd app wait --health` termina en cuanto ve `Degraded`; algunas aplicaciones pasan por ese estado al arrancar:
# si falla, mira los pods antes de darlo por fallo.
sync() {
  local app
  for app in "$@"; do
    say "sync $app"
    argocd app sync "$app" && argocd app wait "$app" --health --timeout 900 || return 1
  done
}
