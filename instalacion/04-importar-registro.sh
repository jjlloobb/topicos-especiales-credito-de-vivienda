#!/usr/bin/env bash
# Paso 4. Crea el registro local con las imágenes ya dentro, a partir del archivo que entrega el dueño del proyecto,
# y lanza cloud-provider-kind (sustituye al paso 4 de platform/runbooks/install.md).
# Uso: instalacion/04-importar-registro.sh <ruta>/kind-registry.tar.gz
# Variables para probarlo sin clúster: REGISTRY_NAME, REGISTRY_PORT, REGISTRY_VOLUME y SOLO_REGISTRO=1 (no usa la red kind
# ni lanza cloud-provider-kind).
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source-path=SCRIPTDIR source=lib.sh
source "$here/lib.sh"

archive="${1:-}"
[ -f "$archive" ] || fail "uso: $0 <ruta>/kind-registry.tar.gz"
name="${REGISTRY_NAME:-kind-registry}"; port="${REGISTRY_PORT:-5001}"; vol="${REGISTRY_VOLUME:-kind-registry-data}"
REG="docker.io/library/registry:3.0.0@sha256:6c5666b861f3505b116bb9aa9b25175e71210414bd010d92035ff64018f9457e"
CPK="registry.k8s.io/cloud-provider-kind/cloud-controller-manager:v0.12.0@sha256:1b97632e5dfec8f83c7e970cf18cedb9e6b707e272011d712cabf6ab59d323c9"

docker ps -a --format '{{.Names}}' | grep -qx "$name" && fail "ya existe un contenedor «$name»"
docker volume inspect "$vol" >/dev/null 2>&1 && fail "ya existe el volumen «$vol»; bórralo si sobra de un intento anterior"
net=()
if [ "${SOLO_REGISTRO:-0}" != 1 ]; then
  docker network inspect kind >/dev/null 2>&1 || fail "no existe la red de Docker «kind»: corre antes 03-crear-cluster.sh"
  net=(--network kind)
fi

if [ -f "$archive.sha256" ]; then
  say "Suma del archivo"
  (cd "$(dirname "$archive")" && sha256sum -c "$(basename "$archive").sha256")
else
  echo "aviso: no hay $archive.sha256; no se comprueba la suma"
fi

say "Restaurar las imágenes en el volumen «$vol» (unos 3 min)"
dir="$(cd "$(dirname "$archive")" && pwd)"; file="$(basename "$archive")"
docker volume create "$vol" >/dev/null
docker run --rm -v "$vol":/data -v "$dir":/in:ro --entrypoint sh "$REG" -c "tar xzf '/in/$file' -C /data"

say "Registro «$name» en 127.0.0.1:$port"
docker run -d --restart=always --name "$name" "${net[@]}" -p "127.0.0.1:$port:5000" -v "$vol":/var/lib/registry "$REG" >/dev/null
for _ in $(seq 1 20); do curl -sf "http://127.0.0.1:$port/v2/" >/dev/null && break; sleep 1; done
n=$(curl -s "http://127.0.0.1:$port/v2/_catalog" | python3 -c 'import json,sys; print(len(json.load(sys.stdin)["repositories"]))')
echo "repositorios en el registro: $n (se esperan 26)"
[ "$n" -ge 26 ] || fail "el registro tiene menos imágenes de las esperadas"

if [ "${SOLO_REGISTRO:-0}" != 1 ]; then
  say "cloud-provider-kind (crea los balanceadores de los Service LoadBalancer)"
  if docker ps -a --format '{{.Names}}' | grep -qx cloud-provider-kind; then
    echo "ya existe: se conserva"
  else
    docker run -d --restart=always --name cloud-provider-kind --network kind -v /var/run/docker.sock:/var/run/docker.sock "$CPK" >/dev/null
  fi
  echo "Listo. Sigue con 05-instalar-argocd.sh (no hagas el paso 5 de install.md: las imágenes ya están)."
fi
