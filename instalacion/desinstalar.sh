#!/usr/bin/env bash
# Borra la instalación de kind: el clúster «vectra» (con todos sus datos), los balanceadores, cloud-provider-kind y,
# salvo --conservar-registro, el registro local y su volumen. No toca el repositorio ni el archivo del registro.
# Uso: instalacion/desinstalar.sh [--conservar-registro]
# Pide escribir «vectra» para confirmar. No se puede deshacer.
set -euo pipefail
keep=0; [ "${1:-}" = "--conservar-registro" ] && keep=1

echo "Se borrará:"
kind get clusters 2>/dev/null | grep -qx vectra && echo "  - el clúster «vectra» y todos sus datos (bases, métricas, secretos)"
docker ps -a --format '{{.Names}}' | grep -E '^(cloud-provider-kind|kindccm-.*)$' | sed 's/^/  - el contenedor /'
if [ "$keep" = 0 ]; then
  docker ps -a --format '{{.Names}}' | grep -qx kind-registry && echo "  - el registro «kind-registry» y su volumen (las imágenes)"
fi
printf 'Escribe «vectra» para confirmar: '
read -r ok
[ "$ok" = vectra ] || { echo "Cancelado."; exit 1; }

kind get clusters 2>/dev/null | grep -qx vectra && kind delete cluster --name vectra
for c in $(docker ps -a --format '{{.Names}}' | grep -E '^(cloud-provider-kind|kindccm-.*)$' || true); do docker rm -f "$c" >/dev/null; echo "borrado $c"; done
if [ "$keep" = 0 ] && docker ps -a --format '{{.Names}}' | grep -qx kind-registry; then
  vol=$(docker inspect kind-registry --format '{{range .Mounts}}{{if eq .Destination "/var/lib/registry"}}{{.Name}}{{end}}{{end}}')
  docker rm -f kind-registry >/dev/null && echo "borrado kind-registry"
  [ -n "$vol" ] && docker volume rm "$vol" >/dev/null && echo "borrado el volumen $vol"
fi
echo "Listo. Para volver a instalar: 03-crear-cluster.sh (y 04-importar-registro.sh si borraste el registro)."
