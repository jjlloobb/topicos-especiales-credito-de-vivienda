#!/usr/bin/env bash
# Paso 3. Crea el clúster kind «vectra» y su red de pods (platform/runbooks/install.md, pasos 1 a 3).
# Se niega si el clúster ya existe.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source-path=SCRIPTDIR source=lib.sh
source "$here/lib.sh"
cd "$VR"

kind get clusters 2>/dev/null | grep -qx vectra && fail "ya existe un clúster «vectra»; este guion no lo toca"

say "Llave de cifrado de etcd (no va a Git)"
if [ ! -f platform/kind/encryption-config.yaml ]; then
  (cd platform/kind && umask 077 && sed "s|GENERAR_CON_openssl_rand_-base64_32|$(openssl rand -base64 32)|" encryption-config.example.yaml > encryption-config.yaml)
else
  echo "ya existe platform/kind/encryption-config.yaml: se conserva"
fi

say "Clúster de 3 nodos (desde platform/kind, por los hostPath relativos)"
(cd platform/kind && kind create cluster --config cluster.yaml)
kubectl config use-context "$KCTX"

say "Calico"
k apply --server-side -f https://raw.githubusercontent.com/projectcalico/calico/v3.33.0/manifests/calico.yaml
k wait --for=condition=Ready node --all --timeout=300s

# Prueba opcional de conformidad del CNI. Solo en un clúster recién creado: con Kyverno instalado (paso 6), su política
# contra comodines en RBAC rechaza el ClusterRole de sonobuoy. Si falla, se informa y se sigue; no deja nada creado.
if ! command -v sonobuoy >/dev/null 2>&1; then
  echo "sonobuoy no está instalado: se salta la prueba de conformidad (opcional)"
elif k get namespace kyverno >/dev/null 2>&1; then
  echo "Kyverno ya está instalado: se salta sonobuoy (su política lo rechazaría)"
else
  say "Conformidad de NetworkPolicy con sonobuoy (tarda varios minutos)"
  if ! sonobuoy run --context "$KCTX" --e2e-focus NetworkPolicy --wait; then
    echo "aviso: sonobuoy falló; la prueba es opcional y se sigue"
  fi
  sonobuoy delete --context "$KCTX" --wait || true
fi
k get nodes
echo "Listo. Sigue con 04-importar-registro.sh."
