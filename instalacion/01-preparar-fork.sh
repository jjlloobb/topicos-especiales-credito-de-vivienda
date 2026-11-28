#!/usr/bin/env bash
# Paso 1. Prepara el clon del fork: `gh` apunta al fork y Argo CD leerá el fork.
# Se corre dentro del clon del fork. Uso: instalacion/01-preparar-fork.sh <tu-usuario-de-github> [--sin-push]
# Cambia `git.kind` en vectra-risk-gitops/components.yaml, regenera las 57 aplicaciones, lo comprueba, hace commit y push.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source-path=SCRIPTDIR source=lib.sh
source "$here/lib.sh"

user="${1:-}"; push=1
[ "${2:-}" = "--sin-push" ] && push=0
[ -n "$user" ] || fail "uso: $0 <tu-usuario-de-github> [--sin-push]"
repo_name="topicos-especiales-credito-de-vivienda"
url="https://github.com/$user/$repo_name.git"
cd "$REPO"
[ -z "$(git status --porcelain -- vectra-risk/vectra-risk-gitops)" ] || fail "vectra-risk/vectra-risk-gitops tiene cambios sin guardar"

if [ "$push" = 1 ]; then
  say "gh: los pull request irán al fork, no al repositorio original"
  gh repo set-default "$user/$repo_name"
fi

say "Argo CD leerá $url"
cd "$VR"
sed -i "s#^  kind: https://github.com/.*#  kind: $url#" vectra-risk-gitops/components.yaml
grep -q "^  kind: $url\$" vectra-risk-gitops/components.yaml || fail "no se pudo cambiar git.kind en components.yaml"
uv run --frozen python vectra-risk-gitops/generate.py
uv run --frozen python vectra-risk-gitops/generate.py --check
n_fork=$(grep -rl "github.com/$user/" vectra-risk-gitops/apps/kind | wc -l)
n_old=$(grep -rlE "github.com/[^/]+/$repo_name" vectra-risk-gitops/apps/kind | xargs -r grep -L "github.com/$user/" | wc -l)
echo "aplicaciones que leen el fork: $n_fork; que leen otro repositorio: $n_old"
[ "$n_old" = 0 ] || fail "quedaron aplicaciones apuntando a otro repositorio"

if [ "$push" = 1 ]; then
  say "commit y push a main del fork"
  git add vectra-risk-gitops
  git commit -m "chore: Argo CD lee este fork"
  git push origin HEAD:main
  echo "Listo. Sigue con 02-herramientas.sh."
else
  echo "Sin push (--sin-push): revisa con «git diff --stat» y súbelo tú."
fi
