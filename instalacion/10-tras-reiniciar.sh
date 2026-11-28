#!/usr/bin/env bash
# Paso 10. Recupera el clúster tras reiniciar o encender la máquina (platform/runbooks/install.md, «Tras reiniciar la máquina»).
# Uso: instalacion/10-tras-reiniciar.sh [--solo-mirar]
#   --solo-mirar  solo informa qué haría falta; no cambia nada.
# Lo que hace, en este orden y solo si hace falta: espera a Kyverno; recrea los pods de la malla y los que quedaron en
# «Unknown»; resiembra la bóveda (que se vacía al reiniciar); si la siembra generó secretos nuevos, reinicia Valkey y el
# límite de peticiones y resincroniza Keycloak; comprueba la dirección del gateway. Medido el 2026-11-27: unos 10 a 17 min.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source-path=SCRIPTDIR source=lib.sh
source "$here/lib.sh"
need_cluster
cd "$VR"
mirar=0; [ "${1:-}" = "--solo-mirar" ] && mirar=1

unknown() { k get pods -A --no-headers 2>/dev/null | awk -v ns="${1:-}" '$4=="Unknown" && (ns=="" || $1==ns) {print $1" "$2}'; }
not_ready_linkerd() { k get pods -n linkerd --no-headers 2>/dev/null | awk '{split($2,a,"/"); if (a[1]!=a[2] || $3!="Running") n++} END{print n+0}'; }
unsynced_es() { k get externalsecrets -A --no-headers 2>/dev/null | grep -vc SecretSynced || true; }

say "Estado"
echo "  pods en Unknown: $(unknown | wc -l)"
echo "  pods de linkerd sin listo: $(not_ready_linkerd)"
echo "  ExternalSecret sin sincronizar: $(unsynced_es)"
echo "  bóveda: $(k get pod -n vault vault-0 -o jsonpath='{.status.phase}' 2>/dev/null || echo 'no existe')"
if [ "$mirar" = 1 ]; then
  say "Gateway"
  platform/kind/gateway-address.sh || true
  echo; echo "(--solo-mirar: no se cambió nada)"; exit 0
fi

say "Kyverno listo (su webhook rechaza cambios mientras arranca)"
k wait -n kyverno deploy/kyverno-admission-controller --for=condition=Available --timeout=600s

if [ "$(not_ready_linkerd)" != 0 ] || [ "$(unknown | wc -l)" != 0 ]; then
  say "Malla: recrear los pods de linkerd"
  k delete pod -n linkerd --all --wait=false
  for d in linkerd-identity linkerd-destination linkerd-proxy-injector; do k rollout status -n linkerd "deploy/$d" --timeout=300s; done
else
  echo "La malla está sana: no se toca"
fi

borrar_unknown() {
  local ns p
  for ns in "$@"; do
    p=$(unknown "$ns" | awk '{print $2}')
    [ -n "$p" ] || continue
    echo "  $ns: $(echo "$p" | wc -l) pods en Unknown"
    # shellcheck disable=SC2086  # nombres de pods, sin espacios
    k delete pod -n "$ns" $p --wait=false >/dev/null
  done
}
if [ "$(unknown | wc -l)" != 0 ]; then
  say "Recrear los pods en Unknown: primero los datos"
  borrar_unknown vectra-data
  for _ in $(seq 1 30); do
    n=$(k get pods -n vectra-data --no-headers | awk '$3!="Completed"{split($2,a,"/"); if(a[1]!=a[2]||$3!="Running")c++} END{print c+0}')
    [ "$n" = 0 ] && break; sleep 6
  done
  borrar_unknown vectra-observability vectra-identity vectra-edge
  sleep 60
  mapfile -t resto < <(unknown | awk '{print $1}' | sort -u)
  [ "${#resto[@]}" = 0 ] || borrar_unknown "${resto[@]}"
fi

say "Esperar a que los pods estén listos (hasta 10 min; product-metrics puede tardar más y no se espera)"
for _ in $(seq 1 60); do
  n=$(k get pods -A --no-headers | awk '$4!="Completed" && $4!="Error" && $2 !~ /^product-metrics/ {split($3,a,"/"); if(a[1]!=a[2]||$4!="Running")c++} END{print c+0}')
  [ "$n" = 0 ] && break; sleep 10
done
echo "  pods sin listo (sin contar product-metrics): $n"

say "Bóveda"
k wait -n vault pod/vault-0 --for=condition=Ready --timeout=300s
platform/kind/seed-vault.sh 2>&1 | tail -2
ident=$(platform/kind/seed-vault.sh identity 2>&1)
echo "$ident" | grep -E "Se generaron|nada que realinear" || echo "$ident" | tail -3

if echo "$ident" | grep -q "Se generaron valores nuevos"; then
  say "Secretos nuevos: realinear Valkey, el límite de peticiones y Keycloak"
  k wait -A externalsecret --all --for=condition=Ready --timeout=300s >/dev/null
  k rollout restart statefulset/valkey-a statefulset/valkey-b statefulset/sentinel-a statefulset/sentinel-b -n vectra-edge
  k rollout restart deployment/envoy-ratelimit -n envoy-gateway-system
  for s in valkey-a valkey-b sentinel-a sentinel-b; do k rollout status "statefulset/$s" -n vectra-edge --timeout=300s; done
  k rollout status deployment/envoy-ratelimit -n envoy-gateway-system --timeout=300s
  argocd login --username admin --password "$(k -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d)" >/dev/null
  sync keycloak || { echo "El primer sync de keycloak falló (conocido): se repite"; sync keycloak; }
else
  echo "La siembra no generó nada nuevo: no hace falta realinear"
fi

say "Gateway"
platform/kind/gateway-address.sh || echo "  Si pide una línea de /etc/hosts, agrégala con sudo: la dirección del gateway puede cambiar al reiniciar."

say "Comprobación"
bash "$here/09-verificar.sh"
