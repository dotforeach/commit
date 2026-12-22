# Negocio (plan Emprendedor)

Módulo opcional para quien emprende: **clientes, cotizaciones y documentos de cobro**, cifrados como el resto de los datos. **No es facturación fiscal**: no reemplaza la facturación electrónica de la DGI ni emite documentos con validez fiscal. Cada PDF lo dice al pie.

## Decisiones

- **Vive dentro del hogar de la persona**, con su misma clave. No hay hogar "de negocio" aparte porque el backend no tiene endpoint para crear hogares adicionales (solo el personal, al registrarse); hacerlo exigiría un flujo criptográfico nuevo en cada cliente. Si más adelante se quiere separar las finanzas del negocio de las personales (o compartir solo el negocio con un socio o contador), ese es el siguiente paso.
- **Se activa creando el perfil del negocio** (Ajustes → Negocio). Hasta entonces no aparece en el menú. El perfil es un `BusinessClient` con `isIssuer = true` (uno por hogar), cifrado igual que un cliente.
- **El plan lo controla el servidor**: crear o cambiar requiere suscripción `BUSINESS_MONTHLY`/`BUSINESS_YEARLY` vigente (cuando `SUBSCRIPTIONS_ENFORCED=true`; en desarrollo siempre se permite). Con el plan vencido el negocio queda de solo lectura: se ve todo, no se pierde nada. Los precios (`$5` / `$50`) son provisionales, en `PLANS` de `receipts.service.ts`.
- **Cobro**: marcar pagado un documento de cobro puede crear el ingreso en una cuenta de la misma moneda.

## Datos

| Tabla | En claro | Cifrado (`payload`) |
|---|---|---|
| `business_clients` | `isIssuer`, revisión | nombre, RUC/cédula, correo, teléfono, dirección, notas (y, en el perfil: impuesto y condiciones por defecto) |
| `business_documents` | tipo (cotización / documento de cobro), estado, número, fechas, moneda, cliente | emisor y cliente (copiados), líneas (descripción, cantidad, precio, descuento, impuesto), notas, condiciones, fecha de cobro |
| `business_counters` | próximo número por hogar y tipo | — |

El servidor nunca ve montos ni nombres. Los importes se calculan en el cliente con aritmética exacta (BigInt, redondeo a la mitad hacia arriba): `web: features/business/business-math.ts`, `app: lib/data/business_math.dart`; deben dar lo mismo.

## Ciclo de vida

`BORRADOR → EMITIDO → (aceptada | rechazada | pagado) → anulado`. Un borrador se edita y se borra. **Al emitir** recibe su número consecutivo (por hogar y tipo, sin huecos ni repetidos, asignado atómicamente en el servidor) y desde ahí no se edita ni se borra: se anula y se crea otro. Reglas en `backend/src/business/business.rules.ts`.

## Endpoints

`GET /api/households/:id/business` · `POST|PUT|DELETE …/business/clients` · `POST|PUT|DELETE …/business/documents` · `POST …/business/documents/:id/status`.

## Más adelante: sistema fiscal

La idea es **exponer** estos datos a un sistema de facturación fiscal, no emitir desde Commit. Como todo va cifrado de extremo a extremo, el servidor no puede entregarlos solo: hará falta un *export* iniciado por la persona desde su dispositivo (ya descifrado: JSON/CSV por documento) o una integración donde el cliente envíe los datos al sistema fiscal. Pendiente de definir con el proveedor elegido.

## Pendiente

- Incluir las tablas de Negocio en el respaldo y la restauración (`backup`).
- Logo del negocio en el PDF.
- Cobros parciales y vínculo directo documento ↔ movimiento (hoy el ingreso se crea sin guardar su id).
- Recurrentes (facturar cada mes a clientes fijos).
- Cifrado del `payload` de los documentos emitidos ya no cambia; no hay firma de integridad adicional.
