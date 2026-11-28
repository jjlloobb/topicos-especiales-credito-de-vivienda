#!/usr/bin/env bash
# Prepara la terminal para la herramienta de verificación (paso 7 y demos). No se ejecuta: se carga, desde vectra-risk/:
#   cd vectra-risk && source ../instalacion/entorno.sh
# Define `vv`, `vectra-verification` y `humo` (system-verification/docs/paso-18-kind.md, F0 paso 9), abre el port-forward
# de la bóveda si no está abierto y exporta lo que la herramienta lee. Repítelo en cada terminal nueva.

_here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source-path=SCRIPTDIR source=lib.sh
source "$_here/lib.sh"
if [ "$(pwd -P)" != "$(cd "$VR" && pwd -P)" ]; then
  echo "Carga este archivo desde vectra-risk/: cd vectra-risk && source ../instalacion/entorno.sh" >&2
  # shellcheck disable=SC2317  # «exit» solo corre si alguien lo ejecuta en vez de cargarlo
  return 1 2>/dev/null || exit 1
fi

# La bóveda: el token de desarrollo de kind está en platform/operators/vault-kind.yaml (en kind no es un secreto).
export VAULT_ADDR=http://127.0.0.1:8200 VAULT_TOKEN=root
if ! curl -sf -o /dev/null "$VAULT_ADDR/v1/sys/health"; then
  echo "Abriendo el port-forward de la bóveda (8200) en segundo plano"
  setsid nohup kubectl --context "$KCTX" port-forward -n vault --address=127.0.0.1 pod/vault-0 8200:8200 >/dev/null 2>&1 &
  for _ in 1 2 3 4 5 6 7 8 9 10; do curl -sf -o /dev/null "$VAULT_ADDR/v1/sys/health" && break; sleep 1; done
fi
curl -sf -o /dev/null "$VAULT_ADDR/v1/sys/health" || echo "aviso: la bóveda no responde en $VAULT_ADDR" >&2

# La imagen de la herramienta, por digest. Con el registro importado ya está en localhost:5001.
if [ -z "${VERIFICATION_IMAGE:-}" ]; then
  docker pull -q localhost:5001/vectra/system-verification:dev >/dev/null 2>&1 || true
  VERIFICATION_IMAGE="$(docker inspect --format '{{index .RepoDigests 0}}' localhost:5001/vectra/system-verification:dev 2>/dev/null)"
  export VERIFICATION_IMAGE
fi
[ -n "${VERIFICATION_IMAGE:-}" ] || echo "aviso: no encuentro la imagen localhost:5001/vectra/system-verification:dev" >&2

export VERIF_HOME="${VERIF_HOME:-$HOME/.vectra-verification}"
mkdir -p "$VERIF_HOME" && chmod 700 "$VERIF_HOME"
kind get kubeconfig --name vectra > "$VERIF_HOME/kubeconfig"
kubectl --context "$KCTX" get secret -n cert-manager vectra-internal-ca -o jsonpath='{.data.ca\.crt}' | base64 -d > "$VERIF_HOME/vectra-ca.pem"
# EVID se calcula una vez por verificación y se guarda; cada terminal nueva lo lee.
[ -s "$VERIF_HOME/evid" ] || printf '%s\n' "$VERIF_HOME/evidence/$(date -u +%Y%m%d)-$(git rev-parse --short HEAD)" > "$VERIF_HOME/evid"
EVID="$(cat "$VERIF_HOME/evid")"; export EVID
mkdir -p "$EVID" && chmod 755 "$EVID"
export VERIFICATION_DIR="$EVID"
GATEWAY_ADDRESS="$(kubectl --context "${KUBE_CONTEXT:-$KCTX}" get svc api-gateway -n vectra-edge -o 'jsonpath={.status.loadBalancer.ingress[0].ip}' 2>/dev/null)"
export GATEWAY_ADDRESS

vv() {
  docker run --rm --name "vectra-verification-$$-$RANDOM" --read-only --tmpfs /tmp --network host \
    --user "$(id -u):$(id -g)" --memory 1g \
    --add-host "vectra.localtest.me:${GATEWAY_ADDRESS:?lee la dirección del gateway: platform/kind/gateway-address.sh}" \
    --security-opt seccomp=system-verification/seccomp/chrome.json \
    --mount type=bind,source="$VERIF_HOME/kubeconfig",target=/kube/config,readonly -e KUBECONFIG=/kube/config \
    --mount type=bind,source="$VERIF_HOME/vectra-ca.pem",target=/certs/ca.pem,readonly -e VERIFICATION_CA_FILE=/certs/ca.pem \
    --mount type=bind,source="$EVID",target=/verification/evidence \
    --mount type=bind,source="$PWD/vectra-risk-gitops/values/kind/case-management.yaml",target=/values/case-management.yaml,readonly \
    --mount type=bind,source="$PWD/reference-model/.out",target=/verification/reference-model/.out,readonly \
    -e VAULT_ADDR -e VAULT_TOKEN -e KUBE_CONTEXT \
    "${VV_EXTRA[@]}" "$VERIFICATION_IMAGE" "$@"
}
vectra-verification() { vv "$@"; }
# shellcheck disable=SC2054  # las comas son parte del valor de --mount
humo() { local VV_EXTRA=(--mount type=bind,source="$PWD/system-verification/docs/kind/humo.py",target=/humo.py,readonly --entrypoint python); vv /humo.py "$@"; }

echo "Listo: vv, vectra-verification, humo y sync disponibles. Gateway ${GATEWAY_ADDRESS:-sin dirección}; evidencia en $EVID."
[ -d reference-model/.out ] || echo "aviso: falta reference-model/.out (make -C reference-model release)" >&2
