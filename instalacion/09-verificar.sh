#!/usr/bin/env bash
# Paso 9. Comprueba el estado del clúster. Solo lectura. Sale 0 si todo está como se espera.
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source-path=SCRIPTDIR source=lib.sh
source "$here/lib.sh"
need_cluster

bad=0
check() { if [ "$2" = "$3" ]; then printf '  ok     %-38s %s\n' "$1" "$2"; else printf '  MAL    %-38s %s (se espera %s)\n' "$1" "$2" "$3"; bad=1; fi; }
info() { printf '  info   %-38s %s\n' "$1" "$2"; }

say "Nodos y pods"
check "nodos Ready" "$(k get nodes --no-headers | awk '$2=="Ready"' | wc -l)" 3
info "pods Running" "$(k get pods -A --no-headers --field-selector=status.phase=Running | wc -l) (unos 93 con todo instalado)"
check "pods con ImagePullBackOff" "$(k get pods -A --no-headers | grep -cE 'ImagePullBackOff|ErrImagePull')" 0
check "pods Pending o Unknown" "$(k get pods -A --no-headers | awk '$4=="Pending"||$4=="Unknown"' | wc -l)" 0

say "Argo CD"
apps=$(k get applications -n argocd --no-headers 2>/dev/null | wc -l)
info "aplicaciones" "$apps (56 con todo instalado)"
raras=$(k get applications -n argocd --no-headers 2>/dev/null | awk '!($2=="Synced" && $3=="Healthy") {print $1"("$2"/"$3")"}' | grep -vE '^(kserve-crd|linkerd-control-plane)\(OutOfSync/Healthy\)$' | tr '\n' ' ')
check "fuera de Synced/Healthy (salvo 2 conocidas)" "${raras:-ninguna}" ninguna
auto=$(k get applications -n argocd -o jsonpath='{range .items[*]}{.metadata.name}{"\t"}{.spec.syncPolicy.automated}{"\n"}{end}' 2>/dev/null | awk -F'\t' '$2!=""' | wc -l)
check "con sincronización automática" "$auto" 0

say "Secretos, gateway y modelo"
es_total=$(k get externalsecrets -A --no-headers 2>/dev/null | wc -l)
es_ok=$(k get externalsecrets -A --no-headers 2>/dev/null | grep -c SecretSynced)
check "ExternalSecret sincronizados" "$es_ok de $es_total" "$es_total de $es_total"
gw=$(k get svc api-gateway -n vectra-edge -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null)
info "dirección del gateway" "${gw:-sin asignar todavía}"
if k get inferenceservices -n vectra-serving >/dev/null 2>&1; then
  info "InferenceService listos" "$(k get inferenceservices -n vectra-serving --no-headers 2>/dev/null | awk '$3=="True"' | wc -l)"
fi
if [ -x "$VR/platform/kind/gateway-address.sh" ] && [ -n "$gw" ]; then
  say "El nombre vectra.localtest.me"
  (cd "$VR" && platform/kind/gateway-address.sh) || echo "  (si pide una línea de /etc/hosts, agrégala con sudo)"
fi

say "Resultado"
[ "$bad" = 0 ] && echo "Todo como se espera." || echo "Hay comprobaciones en MAL: revisa la sección «Problemas conocidos» del README."
exit "$bad"
