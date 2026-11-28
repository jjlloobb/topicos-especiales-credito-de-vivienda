# Paso 0a. Instalar los prerrequisitos

Las herramientas del sistema que los guiones no instalan, con las versiones con que se construyó y probó el proyecto. Las órdenes son para **Ubuntu o Debian**; en otra distribución, instala las mismas versiones con su gestor de paquetes. Después corre `00-comprobar-maquina.sh`.

| Herramienta | Versión | Por qué esa |
|---|---|---|
| Docker Engine (`docker-ce`) | La estable actual | kind necesita Docker nativo; no Docker Desktop ni el de snap |
| `kind` | **v0.33.0** | La de `platform/runbooks/install.md` |
| `kubectl` | **v1.37.0** (sirve de 1.36 a 1.38) | El clúster corre Kubernetes v1.37.0 |
| CLI de Argo CD | **v3.5.6** | La misma que el servidor que instala el chart `argo-cd` 10.11.6 |
| `uv` | La actual | Corre los guiones de Python del repositorio |
| `gh` | La actual | El fork y los pull request |
| Paquetes del sistema | — | `make`, `git`, `curl`, `openssl`, `python3` 3.12 o superior, `qrencode`, `libnss3-tools` (para `certutil`) |

`helm`, `kyverno`, `conftest`, `promtool` y las demás herramientas de verificación **no** se instalan aquí: las descarga el paso 2, con sus sumas comprobadas.

## 1. Paquetes del sistema

```bash
sudo apt-get update
sudo apt-get install -y make git curl openssl ca-certificates python3 qrencode libnss3-tools
python3 --version     # debe ser 3.12 o superior
```

## 2. Docker Engine

```bash
curl -fsSL https://get.docker.com -o get-docker.sh
sudo sh get-docker.sh
sudo usermod -aG docker "$USER"     # cierra sesión y vuelve a entrar para que surta efecto
```

Si la máquina tiene el Docker de snap, desactívalo antes (`platform/runbooks/install.md`, «Antes de instalar: memoria y Docker»): `sudo snap stop --disable docker`.

## 3. kind, kubectl y la CLI de Argo CD, con su suma comprobada

```bash
mkdir -p ~/.local/bin && cd "$(mktemp -d)"

curl -fsSLO https://github.com/kubernetes-sigs/kind/releases/download/v0.33.0/kind-linux-amd64
curl -fsSLO https://github.com/kubernetes-sigs/kind/releases/download/v0.33.0/kind-linux-amd64.sha256sum
sha256sum -c kind-linux-amd64.sha256sum && install -m 0755 kind-linux-amd64 ~/.local/bin/kind

curl -fsSLO https://dl.k8s.io/release/v1.37.0/bin/linux/amd64/kubectl
echo "$(curl -fsSL https://dl.k8s.io/release/v1.37.0/bin/linux/amd64/kubectl.sha256)  kubectl" | sha256sum -c && install -m 0755 kubectl ~/.local/bin/kubectl

curl -fsSLO https://github.com/argoproj/argo-cd/releases/download/v3.5.6/argocd-linux-amd64
curl -fsSL https://github.com/argoproj/argo-cd/releases/download/v3.5.6/cli_checksums.txt | grep ' argocd-linux-amd64$' | sha256sum -c && install -m 0755 argocd-linux-amd64 ~/.local/bin/argocd
```

Si `~/.local/bin` no está en tu `PATH`, añádelo: `echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.bashrc` y abre otra terminal.

## 4. uv y gh

```bash
curl -LsSf https://astral.sh/uv/install.sh | sh

sudo mkdir -p -m 755 /etc/apt/keyrings
curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg | sudo tee /etc/apt/keyrings/githubcli-archive-keyring.gpg >/dev/null
echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" | sudo tee /etc/apt/sources.list.d/github-cli.list >/dev/null
sudo apt-get update && sudo apt-get install -y gh
gh auth login
```

## 5. Comprobar

```bash
kind version            # kind v0.33.0
kubectl version --client
argocd version --client # v3.5.6
uv --version
gh auth status
```

Luego, desde el clon del fork: `bash instalacion/00-comprobar-maquina.sh`.

## Para las demos: commits firmados

`promotion-tool` abre los pull request de promoción de modelos con commits firmados (`governance/docs/paso-20-kind.md`, §1). Solo hace falta para las demos D1 y D2. Con una llave SSH que ya tengas registrada en GitHub como llave de firma:

```bash
git config --global gpg.format ssh
git config --global user.signingkey ~/.ssh/id_ed25519.pub
git config --global commit.gpgsign true
```
