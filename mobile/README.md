# Commit móvil (Flutter)

App móvil de Commit para Android e iOS. Se conecta al **mismo backend** (`/api/...`) y reproduce el cifrado de conocimiento cero de la web: **el servidor nunca ve tus datos**; todo se cifra y descifra en el teléfono.

La interfaz sigue las capturas de referencia de `../imgs`: inicio con accesos directos cuadrados índigo, **Plan de finanzas** con píldoras de ingresos / gastos / disponible y selector Semana · Mes · Trimestre · Año, menú flotante **Vistas del plan**, hoja inferior de opciones y pantalla de **Ajustes**.

## Qué incluye

| Pantalla | Qué hace |
|---|---|
| Ingresar / Desbloquear | Login con email y contraseña (cookie de refresco en el llavero del sistema) y clave de descifrado (Argon2id → KEK → claves X25519/Ed25519/X-Wing). Huella o rostro opcionales. |
| Inicio | Resumen del mes, próximos pagos de deudas y últimos movimientos. Menú «más» (ajustes, bloquear, ayuda, acerca de). |
| Plan de finanzas | Ingresos y gastos por categoría del período, navegación entre períodos, alta de ingreso/gasto con «+». |
| Movimientos | Libro con búsqueda y filtro por cuenta; alta de gasto, ingreso y **transferencia**; mantener presionado para eliminar. |
| Cuentas | Saldos calculados en el dispositivo (tarjetas y préstamos como deuda) y patrimonio. |
| Presupuesto · Deudas · Ahorro y metas | Lectura del presupuesto del mes (gastado vs. presupuestado), deudas con saldo y avance, metas con progreso. |
| Asistente IA | Chat para preguntar por tus datos con tu propia API key de Claude u OpenRouter. Pide aceptar un aviso de privacidad antes de activarse. Ver abajo. |
| Perfil · Ajustes | Hogar activo y estado del cifrado; tema, bloqueo automático, desbloqueo biométrico, redondear montos. |

**Fuera de la app (por ahora, se hace en la web):** crear la cuenta (genera la frase de recuperación de 24 palabras), recuperar con la frase, hogares compartidos y mensajes, facturas por WhatsApp, importar/exportar, editar presupuestos, deudas y metas, y la migración poscuántica de cuentas antiguas. Las cuentas antiguas sin migrar **sí** se pueden abrir (sobre clásico `crypto_box_seal`).

Los totales del plan se calculan en la **moneda base del hogar**; los movimientos en otras monedas no se convierten (la app no descarga cotizaciones).

## Asistente IA (`lib/data/ai`)

- El teléfono habla directo con Anthropic u OpenRouter; las claves no pasan por el servidor de Commit.
- El modelo consulta los datos con herramientas que se calculan en el teléfono. Recibe el resultado de cada consulta, **sin cifrar**.
- Puede **proponer** un gasto, ingreso, deuda, transferencia entre cuentas o abono a una deuda (con texto o con la foto de un comprobante). Solo se guarda al tocar «Guardar»; la foto queda como adjunto cifrado.
- **Negocio** (cotizaciones y cobros): bloqueado por defecto. Con «Permitir documentos de Negocio» la IA puede consultarlos y preparar **borradores**; emitir, cobrar y anular se sigue haciendo a mano. De los clientes solo se envía el nombre (no RUC, correo, teléfono ni dirección).
- Las claves se guardan en el llavero por cuenta y se borran al cerrar sesión. La conversación vive en memoria y se borra al bloquear.
- **Historial:** las conversaciones se guardan cifradas con la clave del hogar en el servidor (`/ai/conversations`), así se ven también en la web. Solo las ve su dueño. No se guardan las fotos; las propuestas recuperadas se muestran pero no se pueden guardar desde ahí.
- **Consumo:** cada respuesta muestra los tokens de entrada y salida, y en «Consumo» queda el historial de las últimas 100 preguntas con el detalle por paso. Ese historial (incluye el texto de la pregunta) se guarda en el llavero del teléfono y se borra al cerrar sesión.
- En OpenRouter, «Exigir retención cero» (activado por defecto) envía `zdr` y `data_collection: deny`.

## Cifrado (`lib/core/crypto`)

Mismo formato que `frontend/src/app/core/crypto` y `backend/src/common/pq-seal.ts`:

- Payload: `versión(1) ‖ nonce(24) ‖ XChaCha20-Poly1305`, AAD `tabla:id:hogar:versiónClave`.
- Claves privadas: AEAD con la KEK de Argon2id (`opsLimit 3`, 128 MiB, en otro isolate).
- Clave del hogar: sobre **X-Wing** (X25519 + ML-KEM-768, draft-11) con firma Ed25519, o `crypto_box_seal` (HSalsa20 + XSalsa20-Poly1305) en cuentas sin migrar.
- Paquetes de Dart puro: `cipherlib` y `hashlib` (sin código nativo).

`test/crypto_interop_test.dart` descifra vectores generados por el código real de la web (libsodium + `@noble/post-quantum`): si pasa, la app abre lo que cifra la web.

## Ejecutar

```bash
cd mobile
flutter pub get
flutter run                                        # emulador Android → http://10.0.2.2:3000 (backend de docker compose)
flutter run --dart-define=API_BASE_URL=http://192.168.1.20:3000   # teléfono físico en tu red
flutter build apk --dart-define=API_BASE_URL=https://tu-dominio   # producción (HTTPS obligatorio)
```

- El tráfico sin cifrar (`http://`) solo está permitido en **debug** (`android/app/src/debug/AndroidManifest.xml`). En producción usa HTTPS: la cookie de refresco es `Secure`.
- Requiere Flutter ≥ 3.50 (usa `package:material_ui`).

## Pruebas

```bash
flutter analyze
flutter test        # cripto con vectores de la web, aritmética decimal, períodos y un flujo completo
                    # login → desbloqueo → plan → cuentas → bloqueo contra un servidor simulado
```

## Estructura

```
lib/
  core/{api,crypto,money,theme}   cliente HTTP, cifrado, decimales exactos (BigInt), tema
  data/                           modelos, repositorio (cifra/descifra por hogar), períodos
  state/                          Riverpod: sesión y bóveda, datos del hogar, ajustes
  features/                       pantallas
  ui/                             widgets compartidos (píldoras, filas, tarjetas)
```


## Funciones de escritura (fase 1)

Además de lo ya existente, la app permite: editar movimientos (toque) y eliminarlos (mantener); crear, editar, archivar y eliminar
cuentas (incluye tarjetas con cierre/pago); crear, copiar del mes anterior y editar el presupuesto; crear/editar deudas y registrar
pagos (gasto + pago de deuda, con capital e interés; la deuda pasa a "saldada" al llegar a cero); crear/editar metas y aportar o
retirar; cambiar de hogar; notificaciones; y **Mi progreso** (puntaje 0–100, ruta de niveles y consejos).

Verificación: `flutter test` (incluye `write_paths_test.dart`, que cifra con los AAD reales). Los cuerpos que arma la app se validan
contra los esquemas zod del backend con `tool/validate_bodies.mjs` (ver el encabezado del script).

## Fase 2

- **Conversión de monedas:** cotizaciones públicas (`/api/exchange-rates/latest`) y manuales del hogar (cifradas) con el mismo orden de prioridad que la web; los totales de Inicio, Plan y Mi progreso ya incluyen cuentas en otras monedas (sin cotización, se dejan fuera).
- **Recurrentes** (`/recurrentes`, desde "Vistas del plan"): reglas diaria/semanal/mensual/anual, confirmación u omisión de las pendientes, y registro automático de las vencidas al abrir Inicio (el servidor evita duplicados entre dispositivos con 409).

## Fase 3

- **Tarjetas** (toque en una cuenta de crédito): resumen estimado por ciclo (consumos + cuota del mes − pagos), vencimiento, cuotas comprometidas y **compra en cuotas** (plan + gasto total + una cuota por resumen).
- **Patrimonio e inversiones** (`/inversiones`): patrimonio neto convertido a la moneda principal, plazos fijos (alta, cobro con interés, eliminación), activos, precios manuales y operaciones (compra/venta/dividendo/interés/comisión, mantener pulsado para eliminar) con tenencias a costo promedio.

## Fase 4

- **Comprobantes:** en un movimiento (al editarlo) o en una deuda: foto con la cámara, galería, PDF u otro archivo (JPG/PNG/WebP, máx. 5 MB, la foto se reduce al tomarla). El nombre y el archivo se cifran en el teléfono; el tipo se detecta por el contenido.
- **Respaldo** (Ajustes → Datos): exporta el JSON portable de Commit (compartir/guardar) e importa un respaldo en el hogar activo sin duplicar (IDs derivados con UUID v5 igual que la web).
- **Mi progreso** ya cuenta inversiones y plazos fijos (nivel "Invertir" y consejo de diversificar).

Permisos: cámara y fotos (iOS `Info.plist`); en Android la cámara/galería se abre con el selector del sistema.

## Fase 5 — hogares compartidos

**Mi hogar** (Perfil → "Mi hogar"): miembros con su rol y estado, tu huella (para que otra persona la verifique antes de darte acceso), invitaciones por email o @usuario (el código del email solo se muestra al crearlo), aceptar invitaciones recibidas o por link/código, **dar acceso** (envuelve todas las versiones de la clave del hogar para la persona, firmadas por ti, verificando que su clave X-Wing esté firmada por ella), cambiar rol, quitar (rota la clave) y salir del hogar.

Interoperabilidad: `test/wrap_interop_test.dart` + `tool/verify_wraps.mjs` comprueban con libsodium y @noble/post-quantum (lo que usa la web) que lo que envuelve la app se abre en la web: sobre clásico, sobre X-Wing, firmas v1/v2, tamaños que exige el backend y la huella.
- **Mensajes** (Vistas del plan → Mensajes, o Mi hogar): chat del hogar (cifrado con la clave del hogar) y privados (clave de conversación X-Wing firmada, o `crypto_box` si alguien aún no migró). Los nuevos llegan por consulta cada 6 s mientras el chat está abierto (no hay canal en vivo ni push todavía). `tool/verify_wraps.mjs` comprueba con libsodium y @noble que la web abre lo que envía la app.
- **Cuenta y claves** (Fase 6): crear cuenta en la app (claves X25519/Ed25519/X-Wing generadas en el teléfono, frase BIP39 de 24 palabras con comprobación de 3 palabras), recuperar con la frase (Desbloqueo → "¿Olvidaste la clave?") y cambiar la clave de descifrado (Ajustes → Seguridad). `tool/validate_account.mjs` valida lo que arma la app contra los esquemas reales del backend y lo abre con libsodium + @scure/bip39. Pendiente: cambiar la frase de recuperación.
- **Fase 7**: migración poscuántica de cuentas antiguas (al desbloquear; se completa con la frase en Ajustes → Frase de recuperación), cambio de la frase de recuperación, Cotizaciones (tipo de dólar y tasas manuales cifradas), exportar a Excel y PDF, bandeja de Comprobantes (subir foto, abrir los sellados, registrar como gasto, vincular WhatsApp) y tarjeta de Primeros pasos. `tool/validate_migration.mjs` valida la migración contra los esquemas y firmas del backend.
- Documento de estado y pendientes: `docs/app-movil-pendientes.md`.
- **Perfil** (Perfil → lápiz): foto (cámara o galería) o avatar de chico o chica, a qué te dedicas (varios trabajos), cédula/DNI/ID fiscal con botón de copiar y notas. Se guardan solo en el teléfono (llavero), por cuenta; se borran al cerrar sesión.
