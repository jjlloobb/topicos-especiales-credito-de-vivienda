# Paso 7. La aplicación

Con la plataforma sana (paso 6), este paso despliega las unidades de Vectra Risk y comprueba el flujo de punta a punta. **No es un guion** porque tiene pasos que hace una persona con un rol: aprobar la política activa y validar y promover el modelo de referencia. Es la parte F0 a F4 de [`system-verification/docs/paso-18-kind.md`](../vectra-risk/system-verification/docs/paso-18-kind.md), con lo que cambia en una instalación desde un fork.

Todas las órdenes corren desde `vectra-risk/`. Prepara la terminal con [`entorno.sh`](entorno.sh), que deja disponibles `sync`, `k`, `vv`, `humo` y `vectra-verification`, abre el port-forward de la bóveda y toma la imagen de la herramienta por digest (repítelo en cada terminal nueva, y después de 7.1.2):

```bash
cd vectra-risk
source ../instalacion/entorno.sh
```

## 7.1 Preparación (F0, pasos 5 a 11)

1. **Identidad en la bóveda.** Genera las contraseñas y semillas TOTP de los diez usuarios sintéticos, y las llaves de los clientes de servicio:

   ```bash
   platform/kind/seed-vault.sh identity
   ```

2. **El paquete del modelo de referencia** (no está en Git; sale igual de los datos sintéticos):

   ```bash
   make -C reference-model release          # deja reference-model/.out/
   make -C reference-model verify-release   # comprueba el paquete; lo pide la guía de gobierno
   ```

   La política normativa sintética vale desde el 1 de enero de 2026 y no tiene fecha de fin: no caduca.

3. **La bóveda, la imagen de la herramienta y las funciones** las prepara `entorno.sh` (arriba): es el bloque de F0, pasos 8 y 9, de `paso-18-kind.md`. Con el registro importado, la imagen `localhost:5001/vectra/system-verification` ya está.

4. **El clon de promoción** (F0, paso 11): un segundo clon **de tu fork**, sin cambios locales y en una rama basada en `main`, donde `promotion-tool` abre los pull request. En ese clon también corre `gh repo set-default <tu-usuario>/topicos-especiales-credito-de-vivienda`. `promotion-tool` exige **commits firmados** y `gh` autenticado ([`00-instalar-prerrequisitos.md`](00-instalar-prerrequisitos.md), al final).

5. **Las credenciales de los usuarios en la terminal**, antes de los pasos de gobierno de 7.2 (los `token.sh` de la guía de gobierno las leen):

   ```bash
   source "${VECTRA_E2E_KEYS_DIR:-${XDG_RUNTIME_DIR:-/tmp}/vectra-e2e-keys}/env"
   ```

## 7.2 Las unidades, en este orden (F2)

El orden importa y no es el de las olas. Con el registro importado **no hay fase F1**: las imágenes ya están.

| # | Qué | Cómo | Documento dueño |
|---|---|---|---|
| 1 | Identidad y borde (U2) | `sync valkey keycloak gateway ratelimit identity-jobs identity-rules identity-monitors` | [`identity-edge/docs/paso-16-kind.md`](../vectra-risk/identity-edge/docs/paso-16-kind.md), §5. Si el primer `sync keycloak` termina `Failed`, repítelo |
| 2 | Registro de decisiones (U3) | `sync decision-registry` | — |
| 3 | Gobierno (U4) | `sync governance` | [`governance/docs/paso-20-kind.md`](../vectra-risk/governance/docs/paso-20-kind.md), §3 |
| 4 | **Política activa** (persona) | `cro-2` propone y `cro-1` aprueba. Va **antes** de la consola | `governance/docs/paso-20-kind.md`, §4, y `governance/runbooks/kind-politica-de-referencia.md` |
| 5 | Servicio del modelo (U5, U6) | `sync model-serving` y los paquetes en el almacén de modelos | [`model-serving/docs/paso-11-kind.md`](../vectra-risk/model-serving/docs/paso-11-kind.md), §0 a §2 |
| 6 | **Modelo de referencia activo** (persona) | Subir, registrar, validar (hasta 30 min), aprobar y promover. La promoción abre un PR **en tu fork**; lo fusionas y sincronizas | `governance/docs/paso-20-kind.md`, §5 |
| 7 | Scoring y explicación (U7) | `sync scoring-explainability` | — |
| 8 | Casos (U8) | `sync case-management` | — |
| 9 | Monitoreo de sesgo (U9) | `sync bias-monitoring` | — |
| 10 | Consola (U10) | `sync console-bff console-spa` | — |
| 11 | Métricas de producto (U11), la última | `sync product-metrics` (puede tardar hasta 30 min en quedar lista) | — |

Comprobación de F2: `system-verification/docs/kind/arranque.sh vectra-edge vectra-identity vectra-data vectra-observability vectra-serving vectra-app vectra-mock` debe salir 0.

## 7.3 Identidad y acceso (F3)

```bash
system-verification/docs/kind/identidad.sh     # solo lectura
humo login                                     # los cinco usuarios por el gateway real
humo consola                                   # la consola en un navegador sin interfaz
```

`humo` la define `entorno.sh`. Espera 30 s entre dos órdenes que usen el mismo usuario: el código TOTP no se reusa y un rechazo cuenta para el bloqueo.

## 7.4 El flujo base (F4): la prueba de que funciona

```bash
humo flujo --delivery /verification/reference-model/.out
```

Esperado: una solicitud llega a «Listo» con su entrada en el registro, la decisión del analista recibe confirmación, y ninguna llamada responde 401 ni 429. **Sin esto no se empieza ninguna demo.**

## 7.5 El navegador

1. **El nombre.** `platform/kind/gateway-address.sh` dice si `vectra.localtest.me` resuelve a la dirección del gateway; si no, imprime la línea que hay que añadir a `/etc/hosts` (con `sudo`).
2. **El certificado.** Confía en la autoridad interna de tu clúster, como explica la sección 7 del [`README.md`](../README.md) raíz:

   ```bash
   kubectl --context kind-vectra get secret -n cert-manager vectra-internal-ca -o jsonpath='{.data.ca\.crt}' | base64 -d > vectra-ca.pem
   certutil -d sql:$HOME/.pki/nssdb -A -t "C,," -n "vectra-internal-ca (kind local)" -i vectra-ca.pem
   ```

Después abre `https://vectra.localtest.me/` y entra con un usuario (paso 8).

Sigue con [`08-usuarios.md`](08-usuarios.md).
