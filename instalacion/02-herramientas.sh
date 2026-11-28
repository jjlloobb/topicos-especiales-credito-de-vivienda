#!/usr/bin/env bash
# Paso 2. Descarga las herramientas fijadas (helm, kyverno, conftest, promtool, etc.) y los charts, con sus sumas comprobadas,
# y corre las pruebas de plataforma que no necesitan clúster. kind, kubectl, la CLI de Argo CD, uv y gh los instalas tú (paso 0).
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source-path=SCRIPTDIR source=lib.sh
source "$here/lib.sh"
cd "$VR"

say "Herramientas en platform/.tools/bin"
bash platform/install-tools.sh
say "Charts en platform/.charts"
bash platform/charts.sh
say "Pruebas de plataforma sin clúster"
make -C platform check
echo "Listo. Sigue con 03-crear-cluster.sh."
