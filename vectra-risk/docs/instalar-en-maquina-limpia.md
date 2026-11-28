# Instalar Vectra Risk en una máquina limpia, desde un fork

Guía para que otra persona (por ejemplo, el docente) levante Vectra Risk en su propia máquina, con un fork del repositorio y un clúster kind nuevo. Ordena los pasos que ya están en `platform/runbooks/install.md` y en `system-verification/docs/paso-18-kind.md`, y añade lo que cambia por usar un fork.

> **Estado de esta guía.** La exportación e importación del registro de imágenes se probó el 28 de noviembre de 2026: las 26 imágenes conservan su digest. **La instalación completa en una máquina limpia no se ha ejecutado nunca de punta a punta.** Si un paso falla, anótalo: es la primera vez que se recorre así.

## Qué se obtiene

| Alcance | Qué queda funcionando | Tiempo estimado |
|---|---|---|
| **Plataforma** (secciones 1 a 6) | Clúster de 3 nodos, Argo CD, malla, políticas, bases, observabilidad | Sin medir de una vez; pocas horas |
| **Aplicación** (sección 7) | Los nueve servicios, Keycloak, el modelo y la consola en `https://vectra.localtest.me` | Sin medir |
| **Demos** (sección 9, opcional) | D1 a D4 con su evidencia | Unos dos días de calendario |

Empieza **sin datos**: sin casos, sin decisiones, sin historial de métricas y con credenciales nuevas para los usuarios.

## 1. Qué necesitas recibir del dueño del proyecto

1. **La dirección del repositorio** para hacer el fork: `https://github.com/jjlloobb/topicos-especiales-credito-de-vivienda`.
2. **El archivo del registro de imágenes**, `kind-registry.tar.gz` (4,8 GB), y su suma `kind-registry.tar.gz.sha256`.

**Por qué el archivo.** El repositorio fija por digest unas 25 imágenes propias (los servicios, Keycloak, el modelo, la herramienta de verificación). Esas imágenes no están en un registro público: viven en el registro local de la máquina donde se construyeron. Una construcción nueva no produce los mismos digest, así que sin el archivo hay que reconstruirlas todas y cambiar sus digest en el fork (sección 5, camino B).

Comprueba el archivo al recibirlo:

```bash
sha256sum -c kind-registry.tar.gz.sha256
```

## 2. La máquina

| Requisito | Valor |
|---|---|
| Sistema | Linux con **Docker Engine nativo** (`docker-ce`). No Docker Desktop (salvo en una máquina de más de 16 GiB), ni el Docker de snap, ni Podman sin root |
| Memoria | **14 GiB como mínimo, 16 GiB recomendados.** Al instalar, `free -h` debe mostrar al menos 8 GiB disponibles |
| Disco | Unos **70 GB libres**: los tres nodos ocupan unos 35 GB, el registro 5 GB y el archivo 4,8 GB |
| Red | Internet durante la instalación: GitHub, los repositorios de charts e imágenes públicas |
| Puertos | El **443** y el **5001** libres |
| Cuentas | Una cuenta de GitHub para el fork, y `gh` con sesión iniciada |

Antes de empezar, aplica los límites de `inotify` de forma persistente (sin ellos, `linkerd-cni` falla en los nodos de trabajo):

```bash
printf 'fs.inotify.max_user_instances=1024\nfs.inotify.max_user_watches=1048576\n' | sudo tee /etc/sysctl.d/99-vectra-kind.conf
sudo sysctl --system
```

Los demás detalles de Docker (desactivar el de snap, el grupo `docker`, credenciales viejas de Docker Desktop) están en `platform/runbooks/install.md`, «Antes de instalar: memoria y Docker».

## 3. El fork y su configuración

Argo CD despliega lo que hay en la rama `main` **del repositorio que se le indique**. Con un fork, ese repositorio tiene que ser el tuyo.

1. **Haz el fork** en GitHub y clónalo:

   ```bash
   gh repo fork jjlloobb/topicos-especiales-credito-de-vivienda --clone
   cd topicos-especiales-credito-de-vivienda
   gh repo set-default <tu-usuario>/topicos-especiales-credito-de-vivienda
   ```

   El `gh repo set-default` es importante: sin él, `gh pr create` en un fork abre los pull request contra el repositorio original.

2. **Apunta Argo CD a tu fork.** La dirección está en un solo sitio, `vectra-risk/vectra-risk-gitops/components.yaml`, clave `git.kind`. Cámbiala y regenera las aplicaciones:

   ```bash
   cd vectra-risk
   sed -i 's#^  kind: https://github.com/.*#  kind: https://github.com/<tu-usuario>/topicos-especiales-credito-de-vivienda.git#' vectra-risk-gitops/components.yaml
   uv run python vectra-risk-gitops/generate.py
   uv run python vectra-risk-gitops/generate.py --check
   git add vectra-risk-gitops && git commit -m "chore: Argo CD lee este fork" && git push
   ```

   `generate.py` reescribe la dirección en los 57 archivos de `vectra-risk-gitops/apps/kind/` (las 56 aplicaciones y la raíz), y `--check` confirma que quedaron coherentes. Probado el 28 de noviembre de 2026 en una copia del repositorio. El fork es público, así que Argo CD lo lee sin credenciales.

3. **Revisiones en el fork.** El repositorio original exige aprobación y siete comprobaciones de CI antes de fusionar. Un fork no hereda esas reglas: tú decides si las activas. En un fork, GitHub Actions viene desactivado hasta que lo habilites.

Desde aquí, todo corre en `vectra-risk/`.

## 4. Herramientas y clúster

1. **Herramientas y charts**, con sus versiones y sumas comprobadas:

   ```bash
   bash platform/install-tools.sh
   bash platform/charts.sh
   make -C platform check     # pruebas que no necesitan clúster
   ```

2. **Llave de etcd, clúster y Calico:** `platform/runbooks/install.md`, pasos 1, 2 y 3. El clúster se llama `vectra` y el contexto, `kind-vectra`.

## 5. Las imágenes

### Camino A (recomendado): importar el registro

Sustituye el primer `docker run` del paso 4 de `install.md` por estas órdenes, que crean el registro con las imágenes ya dentro:

```bash
REG=docker.io/library/registry:3.0.0@sha256:6c5666b861f3505b116bb9aa9b25175e71210414bd010d92035ff64018f9457e
docker volume create kind-registry-data
docker run --rm -v kind-registry-data:/data -v "$PWD":/in:ro --entrypoint sh "$REG" \
  -c 'tar xzf /in/kind-registry.tar.gz -C /data'
docker run -d --restart=always --name kind-registry --network kind -p 127.0.0.1:5001:5000 \
  -v kind-registry-data:/var/lib/registry "$REG"
curl -s localhost:5001/v2/_catalog     # deben salir 26 repositorios
```

(`"$PWD"` es la carpeta donde está `kind-registry.tar.gz`; ajústala si está en otro sitio.) Después lanza `cloud-provider-kind` como dice el mismo paso 4.

Con el camino A **no hagas el paso 5 de `install.md`** ni la fase F1 de `paso-18-kind.md`: las imágenes ya están y sus digest coinciden con los del repositorio.

### Camino B: reconstruir las imágenes

Si no tienes el archivo, sigue el paso 4 de `install.md` tal cual, el paso 5 para las imágenes de plataforma y la fase F1 de `paso-18-kind.md` para las de cada unidad (la tabla de F1 dice qué documento construye cada imagen). Cada digest nuevo se escribe en tu fork, en el archivo que indica cada documento, y se sube a `main`. La guía estima entre 5 y 10 minutos por imagen; construye de una en una por la memoria.

## 6. Argo CD, plataforma y secretos

`platform/runbooks/install.md`, pasos 6 a 9, sin cambios:

- **Paso 6:** instala Argo CD con Helm y aplica `project.yaml` y `root.yaml`. Como ya regeneraste las aplicaciones en la sección 3, apuntan a tu fork.
- **Paso 7:** sincroniza las olas 0 a 5 en el orden de la guía. No hay sincronización automática: cada ola se ordena a mano.
- **Paso 8:** `platform/kind/seed-vault.sh` siembra la bóveda. En una instalación nueva **genera** todos los secretos.
- **Paso 9:** `platform/kind/seed-vault.sh grafana-token`.

Al terminar, la verificación de la sección «Verificación» de `install.md` debe dar todas las aplicaciones `Synced` y `Healthy`, salvo `kserve-crd` y `linkerd-control-plane`, que quedan `OutOfSync` y sanas por diseño.

## 7. La aplicación

`system-verification/docs/paso-18-kind.md`:

| Fase | Qué hace | Nota para el fork |
|---|---|---|
| **F0** | Prerrequisitos, siembra de identidad (`seed-vault.sh identity`), paquete del modelo (`make -C reference-model release`), acceso a la bóveda, imagen de la herramienta de verificación y el clon de promoción | El clon de promoción es **otro clon de tu fork**, con `gh repo set-default` hacia tu fork |
| **F1** | Imágenes y digests | **Se salta con el camino A** |
| **F2** | Sincronizar y arrancar cada unidad | Sin cambios |
| **F3** | Identidad y acceso | Sin cambios |
| **F4** | Flujo base: una solicitud llega a «Listo» y se decide | Es la prueba de que la aplicación funciona |

Para usar la consola desde el navegador hacen falta dos cosas, explicadas en la sección 7 del `README.md` raíz:

1. **El nombre:** una línea en `/etc/hosts` que asocie `vectra.localtest.me` a la dirección del gateway. `platform/kind/gateway-address.sh` imprime la línea exacta.
2. **El certificado:** confiar en la autoridad interna del clúster nuevo (`vectra-internal-ca`).

## 8. Los usuarios

Son los mismos diez usuarios sintéticos, con los mismos roles ([`usuarios-y-roles.md`](usuarios-y-roles.md)), pero **con contraseñas y semillas TOTP nuevas**, generadas en tu bóveda. `seed-vault.sh identity` las guarda en la bóveda (ruta `identity/synthetic-users`) y en un archivo local con permisos solo para tu usuario:

```text
${VECTRA_E2E_KEYS_DIR:-$XDG_RUNTIME_DIR/vectra-e2e-keys}/env
```

Para entrar a la consola, registra la semilla de cada usuario que vayas a usar en una aplicación de autenticación. Las de la máquina del dueño no sirven en tu instalación.

## 9. Las demos (opcional)

Fases F5 a F10 de `paso-18-kind.md`; qué demuestra cada demo está en [`demos.md`](demos.md). Ten en cuenta:

- **Los pull request de las demos van a tu fork.** D1 y D2 cambian archivos por PR (apagar un flujo de red, promover un modelo); `promotion-tool` los abre con tu sesión de `gh`.
- **D4 necesita un día UTC de espera** para que el tablero tenga datos de «ayer».
- **D2 tarda más de una hora** y necesita varios PR seguidos.

## 10. Comprobación final

| Qué comprobar | Cómo | Esperado |
|---|---|---|
| Nodos | `kubectl --context kind-vectra get nodes` | 3 `Ready` |
| Aplicaciones de Argo CD | `kubectl --context kind-vectra get applications -n argocd` | 56; todas `Synced`/`Healthy` salvo las dos ya mencionadas |
| Pods | `kubectl --context kind-vectra get pods -A` | Unos 93 `Running` |
| Imágenes | `kubectl --context kind-vectra get pods -A \| grep -c ImagePullBackOff` | 0 |
| Flujo base | La fase F4 (`humo flujo`) | Todas las llamadas 200 o 204 |
| Consola | `https://vectra.localtest.me` con `analista-1` | La bandeja de casos |

Más órdenes de consulta en [`comandos-kubectl.md`](comandos-kubectl.md).

## Problemas conocidos

| Síntoma | Causa probable | Qué hacer |
|---|---|---|
| Pods en `ImagePullBackOff` | Un digest del fork no está en tu registro | Con el camino A no debería pasar; revisa que el catálogo tenga 26 repositorios |
| `linkerd-cni` falla con `too many open files` | Faltan los límites de `inotify` | Sección 2 |
| `kubectl` lento, sondas que fallan, pods reiniciados | Memoria o CPU insuficientes | Cierra programas; comprueba `free -h`. En portátiles, un cargador de poca potencia puede bajar la CPU |
| `argocd app wait` falla con `Degraded` al arrancar | Algunas aplicaciones pasan por ese estado | Mira los pods antes de darlo por fallo (`install.md`, paso 7) |
| Tras reiniciar la máquina, pods en `Unknown` | Comportamiento conocido de kind con la malla | `install.md`, «Tras reiniciar la máquina» |
| `gh pr create` propone el repositorio original | Falta `gh repo set-default` | Sección 3, punto 1 |

## Qué no cubre esta guía

- **No es una instalación probada.** Lo único medido para esta guía es el registro: exportarlo tomó 4,5 min y restaurarlo 2,5 min, con los 26 digest iguales.
- **Staging y producción** no se desplegaron nunca; esta guía es solo para kind.
- **Los datos** de la instalación original (casos, decisiones, métricas) no se trasladan.

## Para el dueño del proyecto: cómo generar el archivo

En la máquina donde está el registro, con el contenedor `kind-registry` corriendo:

```bash
VOL=$(docker inspect kind-registry --format '{{range .Mounts}}{{if eq .Destination "/var/lib/registry"}}{{.Name}}{{end}}{{end}}')
REG=$(docker inspect kind-registry --format '{{.Config.Image}}')
docker run --rm -v "$VOL":/data:ro -v "$PWD":/out --entrypoint sh "$REG" -c 'tar czf /out/kind-registry.tar.gz -C /data .'
sha256sum kind-registry.tar.gz > kind-registry.tar.gz.sha256
```

El volumen se monta en solo lectura; el registro sigue funcionando mientras se exporta.
