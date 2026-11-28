# Instalar Vectra Risk en una máquina limpia

Todo el proceso para levantar Vectra Risk en otra máquina, desde un fork del repositorio, con un clúster kind nuevo. Cada paso es un guion o un documento de esta carpeta, en orden. Los guiones ejecutan las mismas órdenes que [`platform/runbooks/install.md`](../vectra-risk/platform/runbooks/install.md) y [`system-verification/docs/paso-18-kind.md`](../vectra-risk/system-verification/docs/paso-18-kind.md); esas guías siguen siendo la referencia completa.

> **Estado.** Probado el 28 de noviembre de 2026: la exportación e importación del registro de imágenes (las 26 imágenes conservan su digest), el cambio del repositorio a un fork (las 57 aplicaciones quedan apuntando al fork) y los guiones que no necesitan un clúster nuevo (ver «Qué se probó»). **La instalación completa en una máquina limpia no se ha ejecutado nunca de punta a punta.** Si un paso falla, anótalo: es la primera vez que se recorre así.

## Resumen

| Paso | Archivo | Qué hace | Quién |
|---|---|---|---|
| 0a | [`00-instalar-prerrequisitos.md`](00-instalar-prerrequisitos.md) | Instala Docker, kind, kubectl, la CLI de Argo CD, uv y gh, con versiones y sumas comprobadas | Persona, con órdenes |
| 0 | [`00-comprobar-maquina.sh`](00-comprobar-maquina.sh) | Comprueba requisitos: Docker, memoria, disco, puertos, límites, herramientas. Solo lectura | Guion |
| 1 | [`01-preparar-fork.sh`](01-preparar-fork.sh) | Apunta `gh` y Argo CD al fork, regenera las aplicaciones y las sube | Guion |
| 2 | [`02-herramientas.sh`](02-herramientas.sh) | Descarga las herramientas y charts fijados y corre las pruebas sin clúster (unos 8 min) | Guion |
| 3 | [`03-crear-cluster.sh`](03-crear-cluster.sh) | Llave de etcd, clúster de 3 nodos y Calico | Guion |
| 4 | [`04-importar-registro.sh`](04-importar-registro.sh) | Crea el registro local con las imágenes del archivo, y `cloud-provider-kind` | Guion |
| 5 | [`05-instalar-argocd.sh`](05-instalar-argocd.sh) | Argo CD, sesión, proyecto y aplicación raíz | Guion |
| 6 | [`06-plataforma.sh`](06-plataforma.sh) | Sincroniza la plataforma ola por ola y siembra la bóveda | Guion |
| 7 | [`07-aplicacion.md`](07-aplicacion.md) | Despliega las unidades, la política y el modelo, y prueba el flujo base | Persona, con órdenes |
| 8 | [`08-usuarios.md`](08-usuarios.md) | Credenciales nuevas de los diez usuarios y cómo registrarlas | Persona |
| 9 | [`09-verificar.sh`](09-verificar.sh) | Comprueba nodos, pods, Argo CD, secretos y gateway. Solo lectura | Guion |
| 10 | [`10-tras-reiniciar.sh`](10-tras-reiniciar.sh) | Recupera el clúster después de reiniciar o encender la máquina. Con `--solo-mirar`, solo informa | Guion |
| — | [`entorno.sh`](entorno.sh) | Se carga (`source`) para tener `vv`, `humo` y `vectra-verification` en el paso 7 y en las demos | Guion |
| — | [`desinstalar.sh`](desinstalar.sh) | Borra el clúster y, si se pide, el registro. Pide confirmación | Guion |
| — | [`exportar-registro.sh`](exportar-registro.sh) | **Para el dueño del proyecto:** genera el archivo del registro | Guion |

Los guiones se ejecutan desde la raíz del clon, por ejemplo `bash instalacion/03-crear-cluster.sh`. Comparten [`lib.sh`](lib.sh), que define la función `sync` de Argo CD y el contexto `kind-vectra`.

## Qué necesitas antes de empezar

### Del dueño del proyecto

1. **El repositorio** para hacer el fork: `https://github.com/jjlloobb/topicos-especiales-credito-de-vivienda`.
2. **El archivo del registro de imágenes**, `kind-registry.tar.gz` (4,8 GB), y su suma `kind-registry.tar.gz.sha256`.

**Por qué el archivo.** El repositorio fija por digest unas 25 imágenes propias (los servicios, Keycloak, el modelo, la herramienta de verificación). No están en un registro público: viven en el registro local de la máquina donde se construyeron, y una construcción nueva no produce los mismos digest. Con el archivo, los digest coinciden sin tocar nada. Sin él, hay que reconstruir cada imagen y escribir su digest nuevo en el fork (fase F1 de `paso-18-kind.md`, entre 5 y 10 minutos por imagen).

### La máquina

| Requisito | Valor |
|---|---|
| Sistema | Linux con **Docker Engine nativo** (`docker-ce`); no Docker Desktop salvo en una máquina de más de 16 GiB, ni el Docker de snap, ni Podman sin root |
| CPU | **6 hilos como mínimo, 8 recomendados.** Los pods de cada nodo de trabajo piden unos 4,7 núcleos, y cada nodo de kind ve los hilos de la máquina: con menos, quedan pods en `Pending` |
| Memoria | **14 GiB como mínimo, 16 GiB recomendados**; 8 GiB disponibles al instalar |
| Disco | Unos **70 GB libres** |
| Red | Internet durante la instalación |
| Puertos | **443** y **5001** libres |
| Herramientas que instalas tú | `kind` v0.33.0, `kubectl` v1.37.0, la CLI de Argo CD v3.5.6, `uv`, `make`, `git`, `curl`, `openssl`, `python3` 3.12 o superior, `gh` con sesión iniciada, `qrencode` y `certutil`. Opcional: `sonobuoy`. Todo en [`00-instalar-prerrequisitos.md`](00-instalar-prerrequisitos.md) |
| Cuentas | Una cuenta de GitHub. Para las demos, commits firmados (los pide `promotion-tool`) |

Los límites de `inotify`, de forma persistente (sin ellos, la malla falla en los nodos):

```bash
printf 'fs.inotify.max_user_instances=1024\nfs.inotify.max_user_watches=1048576\n' | sudo tee /etc/sysctl.d/99-vectra-kind.conf
sudo sysctl --system
```

## El recorrido

```bash
# Prerrequisitos: 00-instalar-prerrequisitos.md (una vez)

# Fork y clon
gh repo fork jjlloobb/topicos-especiales-credito-de-vivienda --clone
cd topicos-especiales-credito-de-vivienda

bash instalacion/00-comprobar-maquina.sh                 # todo en «ok» antes de seguir
bash instalacion/01-preparar-fork.sh <tu-usuario>        # commit y push a main de tu fork
bash instalacion/02-herramientas.sh
bash instalacion/03-crear-cluster.sh
bash instalacion/04-importar-registro.sh <ruta>/kind-registry.tar.gz
bash instalacion/05-instalar-argocd.sh
bash instalacion/06-plataforma.sh
# 07-aplicacion.md y 08-usuarios.md: a mano, con las órdenes que traen
bash instalacion/09-verificar.sh

# Cada vez que reinicies o enciendas la máquina
bash instalacion/10-tras-reiniciar.sh
```

Después de cada guion, lee el último mensaje: dice si terminó bien y cuál es el siguiente paso.

## Qué se obtiene y cuánto tarda

| Hasta | Qué funciona | Tiempo |
|---|---|---|
| Paso 6 | Clúster, Argo CD, malla, políticas, bases, observabilidad | Sin medir de una vez; pocas horas |
| Paso 7 | La aplicación: la consola en `https://vectra.localtest.me` y el flujo de un caso | Sin medir. Solo la validación del modelo tarda hasta 30 min |
| Demos (opcional) | D1 a D4 con su evidencia: fases F5 a F10 de `paso-18-kind.md` y [`docs/demos.md`](../vectra-risk/docs/demos.md) | Unos dos días de calendario |

Empieza **sin datos**: sin casos, sin decisiones, sin historial de métricas y con credenciales nuevas.

## Qué cambia por usar un fork

- **Argo CD lee tu fork.** La dirección está en un solo sitio, `vectra-risk/vectra-risk-gitops/components.yaml` (clave `git.kind`), y `generate.py` la propaga a las 57 aplicaciones. Lo hace el paso 1.
- **Los pull request van a tu fork.** Sin `gh repo set-default`, `gh pr create` en un fork abre los PR contra el repositorio original. El paso 1 lo configura en el clon principal; el clon de promoción del paso 7 también lo necesita.
- **Las reglas de revisión no se heredan.** El original exige aprobación y siete comprobaciones de CI; en tu fork decides tú. GitHub Actions viene desactivado en un fork.

## Usar lo instalado

| Qué | Cómo | Usuario |
|---|---|---|
| **La consola** | `https://vectra.localtest.me` (requiere la línea de `/etc/hosts` y el certificado del paso 7.5) | Los del paso 8 |
| **Argo CD** | `kubectl --context kind-vectra port-forward -n argocd svc/argo-cd-argocd-server 8080:443` y abre `https://localhost:8080` | `admin`; la contraseña: `kubectl --context kind-vectra -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' \| base64 -d` |
| **Grafana** | `kubectl --context kind-vectra port-forward -n vectra-observability svc/kube-prometheus-stack-grafana 13000:80` y abre `http://localhost:13000` | Usuario y contraseña en el `Secret` `grafana-admin` de `vectra-observability` (claves `admin-user` y `admin-password`). Por el gateway no se puede entrar en kind |
| **Órdenes de consulta** | [`vectra-risk/docs/comandos-kubectl.md`](../vectra-risk/docs/comandos-kubectl.md) | — |

## Detener, reiniciar y borrar

- **Liberar memoria sin perder nada:** `docker stop vectra-worker vectra-worker2 vectra-control-plane`. Para volver: `docker start vectra-control-plane vectra-worker vectra-worker2` y luego `10-tras-reiniciar.sh`.
- **Tras reiniciar o encender la máquina:** `10-tras-reiniciar.sh`. Los pods con malla suelen quedar en `Unknown` y la bóveda pierde lo sembrado; el guion lo recupera con las mismas credenciales. La dirección del gateway puede cambiar: si cambia, el guion imprime la línea nueva para `/etc/hosts`.
- **Borrar todo:** `desinstalar.sh` (o `desinstalar.sh --conservar-registro` para no tener que volver a importar las imágenes). Se pierden los datos, las métricas y las credenciales.

## Problemas conocidos

| Síntoma | Causa probable | Qué hacer |
|---|---|---|
| Pods en `Pending` con `Insufficient cpu` | La máquina tiene menos de 6 hilos | Hace falta una máquina con más CPU; no se puede compensar con memoria |
| Pods en `ImagePullBackOff` | Un digest no está en tu registro | Con el archivo no debería pasar; comprueba que el paso 4 contó 26 repositorios |
| `linkerd-cni` falla con `too many open files` | Faltan los límites de `inotify` | Sección «La máquina» |
| `kubectl` lento, sondas que fallan, pods reiniciados | Falta memoria o CPU | Cierra programas; en un portátil, un cargador de poca potencia puede bajar la CPU |
| `argocd app wait` falla con `Degraded` al arrancar | Algunas aplicaciones pasan por ese estado | Mira los pods y repite el guion: sincronizar algo ya sano no cambia nada |
| El primer `sync keycloak` termina `Failed` | El HPA aún no encuentra el StatefulSet | Repítelo |
| Tras reiniciar la máquina, pods en `Unknown` | Comportamiento conocido de kind con la malla | `install.md`, «Tras reiniciar la máquina» |
| `gh pr create` propone el repositorio original | Falta `gh repo set-default` | Paso 1 |
| Descargas de imágenes que fallan con `toomanyrequests` | Límite de descargas anónimas de Docker Hub | Espera unas horas, o inicia sesión con `docker login` y repite el paso que falló |
| El webhook de Kyverno rechaza cambios justo después de arrancar | Kyverno aún no está listo | Espera un minuto y repite; `10-tras-reiniciar.sh` ya lo espera |

## Qué se probó

El 28 de noviembre de 2026, en la máquina del dueño del proyecto (que ya tiene el clúster, así que los guiones que crean cosas se probaron en paralelo, con otros nombres y puertos):

| Guion | Cómo se probó | Resultado |
|---|---|---|
| `exportar-registro.sh` | Sus órdenes, sobre el registro real | Archivo de 4,8 GB en 4,5 min. Repetido con el archivo ya creado: se niega a sobrescribirlo |
| `04-importar-registro.sh` | Con el archivo real, `SOLO_REGISTRO=1`, en el puerto 5099 y con otro nombre de contenedor y volumen | Suma correcta, 26 repositorios en 2 min y el mismo digest que el original. Repetido: se niega. Una prueba previa comparó las 26 etiquetas y todos los digest que despliega el repositorio: iguales |
| `01-preparar-fork.sh` | Con `--sin-push` en una copia desechable del repositorio | Los 57 archivos de aplicaciones apuntan al fork, ninguno al original, y `generate.py --check` pasa. Sin argumento, muestra el uso |
| `00-comprobar-maquina.sh` | En la máquina del dueño | Marca como «FALTA» el puerto 443, el 5001, el clúster y el registro ya existentes, y avisa del Docker de snap y de un `kubectl` 1.35 |
| `09-verificar.sh` | Contra el clúster del dueño | 3 nodos, 93 pods, 56 aplicaciones, 71 `ExternalSecret` sincronizados, 0 con sincronización automática, el gateway responde: «Todo como se espera» |
| `03-crear-cluster.sh` | Con el clúster ya creado | Se niega a tocarlo |
| `00-instalar-prerrequisitos.md` | Las descargas de kind, kubectl y la CLI de Argo CD, en una carpeta temporal | Las tres sumas correctas; dan v0.33.0, v1.37.0 y v3.5.6 |
| `02-herramientas.sh` | `make -C platform check`, la parte que corre las pruebas | Pasa: 1 122 pruebas de plataforma y todas las de políticas, en 7,5 min |
| `entorno.sh` | Cargado desde `vectra-risk/`, y `humo modelos` a través de él | Abre la bóveda, toma la imagen por digest y responde con los dos modelos. Desde otra carpeta, se niega |
| `10-tras-reiniciar.sh` | `--solo-mirar` y modo completo, contra el clúster sano del dueño | Informa bien; en modo completo no toca la malla ni los pods, la siembra conserva todo y termina «Todo como se espera» en 48 s. Las ramas de recuperación (recrear la malla y los pods en `Unknown`, realinear secretos) son las órdenes del arranque en frío del 27 de noviembre, pero no se ejercitaron con el guion |
| Cobertura | Cruce de las aplicaciones de `vectra-risk-gitops/apps/kind/` con las que sincronizan los pasos 6, 7 y 10, y de cada archivo que cita la carpeta | Las 55 aplicaciones (más la raíz) se sincronizan en algún paso, tras añadir `readonly-agent-rbac-kind`, que faltaba también en `install.md`. Todos los archivos citados existen |
| `03`, `05` y `06` (simulados) | En una copia desechable, con `kind`, `kubectl`, `helm`, `argocd` y `sonobuoy` sustituidos por simuladores que anotan lo que reciben | Los tres llegan al final. 03 y 05 emiten exactamente las órdenes de `install.md`; 06 sincroniza las 45 aplicaciones de plataforma en el orden de `install.md`, con las dos siembras de la bóveda en su sitio. 03 sigue si `sonobuoy` falla y se lo salta si Kyverno ya está instalado |
| Todos | `shellcheck -x` y `bash -n` | Sin avisos |

**No se ejecutaron contra un clúster real:** `03-crear-cluster.sh`, `05-instalar-argocd.sh` y `06-plataforma.sh` (solo simulados, ver arriba) y `desinstalar.sh`; necesitan una máquina sin clúster o destruirían el del dueño. De `02-herramientas.sh` se ejecutó la parte de pruebas, no las descargas. Sus órdenes son las de `install.md`, que se ejecutaron por separado entre el 14 y el 19 de noviembre de 2026. Los pasos 7 y 8 son de una persona y siguen las guías de cada unidad.
