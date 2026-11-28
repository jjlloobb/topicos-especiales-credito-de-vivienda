#!/usr/bin/env bash
# Para el dueño del proyecto: exporta el registro local de imágenes a un archivo, para entregarlo junto con el fork.
# Uso: instalacion/exportar-registro.sh [carpeta-de-salida]   (por omisión, la carpeta actual)
# Monta el volumen del registro en solo lectura: el registro sigue funcionando mientras se exporta (unos 5 min, unos 5 GB).
set -euo pipefail
out="$(cd "${1:-.}" && pwd)"
docker ps --format '{{.Names}}' | grep -qx kind-registry || { echo "ERROR: no hay un contenedor «kind-registry» corriendo" >&2; exit 1; }
vol=$(docker inspect kind-registry --format '{{range .Mounts}}{{if eq .Destination "/var/lib/registry"}}{{.Name}}{{end}}{{end}}')
img=$(docker inspect kind-registry --format '{{.Config.Image}}')
[ -n "$vol" ] || { echo "ERROR: no encuentro el volumen de /var/lib/registry" >&2; exit 1; }
[ -e "$out/kind-registry.tar.gz" ] && { echo "ERROR: ya existe $out/kind-registry.tar.gz" >&2; exit 1; }
echo "Exportando el volumen $vol a $out/kind-registry.tar.gz"
docker run --rm -v "$vol":/data:ro -v "$out":/out --entrypoint sh "$img" -c 'tar czf /out/kind-registry.tar.gz -C /data .'
(cd "$out" && sha256sum kind-registry.tar.gz > kind-registry.tar.gz.sha256)
ls -lh "$out/kind-registry.tar.gz"
echo "Entrega kind-registry.tar.gz y kind-registry.tar.gz.sha256."
