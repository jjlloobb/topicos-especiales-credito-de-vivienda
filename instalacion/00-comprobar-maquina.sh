#!/usr/bin/env bash
# shellcheck disable=SC2015  # ok, no y warn siempre devuelven 0: el «|| …» solo corre si la condición falla
# Paso 0. Comprueba que la máquina sirve para instalar Vectra Risk en kind. Solo lectura: no cambia nada.
# Sale 0 si todo cumple y 1 si algo no cumple. Los avisos no hacen fallar.
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source-path=SCRIPTDIR source=lib.sh
source "$here/lib.sh"

bad=0
ok() { printf '  ok     %s\n' "$*"; }
no() { printf '  FALTA  %s\n' "$*"; bad=1; }
warn() { printf '  aviso  %s\n' "$*"; }

say "Sistema y Docker"
[ "$(uname -s)" = Linux ] && ok "Linux" || no "Linux (es $(uname -s))"
if docker version --format '{{.Server.Version}}' >/dev/null 2>&1; then
  ok "Docker responde ($(docker version --format '{{.Server.Version}}'))"
  case "$(docker info --format '{{.OperatingSystem}}' 2>/dev/null)" in
    *Desktop*) warn "Docker Desktop: solo sirve con más de 16 GiB y 10 GiB asignados (install.md)";;
  esac
  docker context show 2>/dev/null | grep -qx default || warn "contexto de Docker distinto de «default»: $(docker context show)"
  command -v snap >/dev/null && snap list docker >/dev/null 2>&1 && warn "Docker de snap instalado: desactívalo (install.md, «Antes de instalar»)"
else
  no "Docker no responde (¿instalado? ¿tu usuario está en el grupo docker?)"
fi

say "CPU, memoria y disco"
cpus=$(nproc)
# Cada nodo de kind ve todos los hilos de la máquina, y los pods de cada nodo de trabajo piden unos 4,7 núcleos.
if [ "$cpus" -ge 8 ]; then ok "CPU: $cpus hilos"
elif [ "$cpus" -ge 6 ]; then warn "CPU: $cpus hilos (funciona justo; se recomiendan 8)"
else no "CPU: $cpus hilos: hacen falta al menos 6 (los nodos de trabajo piden unos 4,7 núcleos cada uno)"; fi
mem=$(awk '/MemTotal/{printf "%d", $2/1048576}' /proc/meminfo)
avail=$(awk '/MemAvailable/{printf "%d", $2/1048576}' /proc/meminfo)
[ "$mem" -ge 14 ] && ok "RAM total ${mem} GiB (mínimo 14, recomendado 16)" || no "RAM total ${mem} GiB: hacen falta al menos 14"
[ "$avail" -ge 8 ] && ok "RAM disponible ${avail} GiB" || warn "RAM disponible ${avail} GiB: cierra programas hasta tener 8 antes de instalar"
disk=$(df -BG --output=avail "$(docker info --format '{{.DockerRootDir}}' 2>/dev/null || echo /)" 2>/dev/null | tail -1 | tr -dc 0-9)
[ "${disk:-0}" -ge 70 ] && ok "disco libre ${disk} GB" || no "disco libre ${disk:-?} GB: hacen falta unos 70"

say "Límites del sistema"
inst=$(sysctl -n fs.inotify.max_user_instances 2>/dev/null || echo 0)
watch=$(sysctl -n fs.inotify.max_user_watches 2>/dev/null || echo 0)
[ "$inst" -ge 1024 ] && ok "fs.inotify.max_user_instances=$inst" || no "fs.inotify.max_user_instances=$inst: debe ser 1024 (ver README, paso 0)"
[ "$watch" -ge 1048576 ] && ok "fs.inotify.max_user_watches=$watch" || no "fs.inotify.max_user_watches=$watch: debe ser 1048576"
[ -f /etc/sysctl.d/99-vectra-kind.conf ] && ok "límites persistentes en /etc/sysctl.d/99-vectra-kind.conf" || warn "los límites no están en /etc/sysctl.d: no sobreviven a un reinicio"

say "Puertos"
for p in 443 5001; do
  if ss -ltn 2>/dev/null | awk '{print $4}' | grep -qE "[:.]$p\$"; then no "el puerto $p está ocupado"; else ok "puerto $p libre"; fi
done

say "Clúster previo"
if kind get clusters 2>/dev/null | grep -qx vectra; then no "ya existe un clúster «vectra»"; else ok "no hay clúster «vectra»"; fi
docker ps -a --format '{{.Names}}' 2>/dev/null | grep -qx kind-registry && no "ya existe un contenedor «kind-registry»" || ok "no hay contenedor «kind-registry»"

say "Herramientas"
have() { command -v "$1" >/dev/null 2>&1; }
have kind && { v=$(kind version 2>/dev/null | awk '{print $2}'); [ "$v" = v0.33.0 ] && ok "kind $v" || warn "kind $v (la probada es v0.33.0)"; } || no "kind (v0.33.0)"
if have kubectl; then
  kv=$(kubectl version --client -o json 2>/dev/null | python3 -c 'import json,sys;print(json.load(sys.stdin)["clientVersion"]["gitVersion"])' 2>/dev/null)
  km=$(echo "$kv" | sed -E 's/^v1\.([0-9]+).*/\1/')
  if [ "${km:-0}" -ge 36 ] && [ "${km:-0}" -le 38 ]; then ok "kubectl $kv"; else warn "kubectl $kv: la soportada con el clúster v1.37 es de la 1.36 a la 1.38"; fi
else
  no "kubectl (1.36 a 1.38)"
fi
have argocd && ok "argocd $(argocd version --client --short 2>/dev/null | head -1)" || no "CLI de Argo CD (misma versión menor que el chart argo-cd 10.11.6)"
for t in uv git curl openssl gh python3; do have "$t" && ok "$t" || no "$t"; done
have python3 && python3 -c 'import sys; sys.exit(0 if sys.version_info >= (3, 12) else 1)' && ok "python3 3.12 o superior" || no "python3 3.12 o superior"
have gh && { gh auth status >/dev/null 2>&1 && ok "gh con sesión iniciada" || no "gh sin sesión: gh auth login"; }
[ "$(git config --get commit.gpgsign 2>/dev/null)" = true ] && ok "commits firmados (los pide promotion-tool)" || warn "commits sin firmar: promotion-tool los pide para las demos (governance/docs/paso-20-kind.md, §1)"
have sonobuoy && ok "sonobuoy (opcional)" || warn "sonobuoy no está: el paso 3 se salta la prueba de NetworkPolicy"
[ -x "$VR/platform/.tools/bin/helm" ] && ok "helm en platform/.tools/bin" || warn "helm aún no está en platform/.tools/bin: lo instala 02-herramientas.sh"

say "Resultado"
if [ "$bad" = 0 ]; then echo "La máquina cumple. Sigue con 01-preparar-fork.sh."; else echo "Hay requisitos sin cumplir (FALTA). Corrígelos antes de seguir."; fi
exit "$bad"
