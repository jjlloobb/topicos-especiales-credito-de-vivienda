# Paso 8. Los usuarios

Tu instalación tiene los mismos diez usuarios sintéticos que la original, con los mismos roles, pero **con contraseñas y semillas TOTP nuevas**: las generó tu bóveda en el paso 7.1. Las de la máquina del dueño no sirven aquí.

| Usuarios | Rol | Pantalla de inicio |
|---|---|---|
| `analista-1`, `analista-2` | analista | Bandeja de casos; es el único rol que decide un caso |
| `cro-1`, `cro-2` | cro | Bandeja de casos, modelos y congelamientos |
| `cumplimiento-1`, `cumplimiento-2` | cumplimiento | Congelamientos; el único que resuelve uno |
| `ingeniero-1`, `ingeniero-2` | ingeniero_riesgo | Modelos |
| `operacion-1`, `operacion-2` | operacion | Sin vistas en la consola |

Qué ve y qué puede hacer cada rol: [`vectra-risk/docs/usuarios-y-roles.md`](../vectra-risk/docs/usuarios-y-roles.md).

## Dónde están las credenciales

`seed-vault.sh identity` las deja en dos sitios:

- en la bóveda, ruta `identity/synthetic-users`;
- en un archivo local, legible solo por tu usuario: `${VECTRA_E2E_KEYS_DIR:-$XDG_RUNTIME_DIR/vectra-e2e-keys}/env`, con variables `SYNTH_<USUARIO>_PASSWORD` y `SYNTH_<USUARIO>_TOTP_SEED` (por ejemplo, `SYNTH_ANALISTA_1_PASSWORD`).

## Registrar un usuario en el teléfono

En **tu propia terminal** (imprime secretos: no lo hagas en una pantalla compartida), con `qrencode` instalado:

```bash
source "${VECTRA_E2E_KEYS_DIR:-$XDG_RUNTIME_DIR/vectra-e2e-keys}/env"
U=ANALISTA_1; NAME=analista-1
P="SYNTH_${U}_PASSWORD"; S="SYNTH_${U}_TOTP_SEED"
echo "Contraseña: ${!P}"
qrencode -t ANSIUTF8 "otpauth://totp/Vectra:${NAME}?secret=${!S}&issuer=Vectra&algorithm=SHA1&digits=6&period=30"
```

Escanea el código con una aplicación de autenticación. Al entrar a la consola, pide usuario, contraseña y el código de seis dígitos.

## Reglas que conviene saber

- **Un código por ventana de 30 s.** Dos entradas seguidas del mismo usuario reusan el código y la segunda se rechaza; ese rechazo cuenta para el bloqueo (5 intentos).
- **Un usuario, un dueño.** Los guiones de verificación usan los usuarios `-1` (y `analista-2`); para entrar a mano usa los `-2`, salvo el analista.
- **Las credenciales sobreviven a un reinicio** de la máquina: al resembrar la bóveda se recuperan del clúster, no se regeneran.

Sigue con `09-verificar.sh`.
