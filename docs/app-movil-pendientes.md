# App móvil (Flutter) — estado y pendientes

La app vive en `mobile/` y habla con el mismo backend que la web (cifrado de conocimiento cero, igual que la web).
Versión actual: **1.8.0 (build 10)**. Se ve en el pie de Inicio, Ajustes y la pantalla de ingreso.

## Qué incluye hoy

- Deudas: al crear una se puede indicar en qué cuenta entró el dinero prestado (web y app). Suma al saldo y a lo disponible, sin contar como ingreso.
Inicio, plan, movimientos, cuentas y tarjetas (ciclos y cuotas), presupuesto, deudas, ahorro y metas, recurrentes,
patrimonio e inversiones, progreso, notificaciones, conversión de monedas y cotizaciones manuales, comprobantes
adjuntos y bandeja de comprobantes (WhatsApp/foto), hogares compartidos (invitar, dar acceso, rotar, salir),
mensajes (chat del hogar y privados), crear cuenta, recuperar con la frase, cambiar clave y frase, migración
poscuántica, respaldo JSON/Excel/PDF, desbloqueo con huella o rostro, tablets (en horizontal usa casi todo el ancho; si no, columna centrada de 720 px), plantillas de PDF
en Negocio (Clásica, Moderna, Minimalista), con color a elegir (negro, azul, rojo, verde o índigo; las mismas en la web, y la de por defecto se guarda en "Mi negocio") y foto de perfil (solo en el teléfono).

## Cómo compilar
```bash
cd mobile
flutter build apk --release --dart-define=API_BASE_URL=https://api-commit.dotforeach.com
```
El APK queda en `mobile/build/app/outputs/flutter-apk/app-release.apk`. Hoy se firma con la clave de depuración:
sirve para instalar a mano, **no para Play Store**.

## Verificación contra la web y el backend
Herramientas en `mobile/tool/` (usan los esquemas y verificadores reales del backend, libsodium y @noble):
`validate_bodies.mjs`, `validate_account.mjs`, `validate_migration.mjs`, `verify_wraps.mjs`, `phrase_vectors.mjs`.
Los pasos para correrlas están en el encabezado de cada archivo.

## Pendientes y qué se necesita para resolverlos

| Pendiente | Qué hace falta |
|---|---|
| Publicar en Play Store | Crear un keystore y guardarlo con respaldo (perderlo impide actualizar). Luego configurar la firma en `android/app/build.gradle.kts` y generar `flutter build appbundle`. Definir el id definitivo de la app (hoy es el de ejemplo de Flutter), ficha de la tienda, política de privacidad y capturas. |
| App en iPhone | Una Mac con Xcode y cuenta de Apple Developer. En Linux no se puede compilar iOS. |
| Notificaciones push | Proyecto de Firebase propio con su `google-services.json`. Decidir si el backend envía los push y con qué eventos. |
| Mensajes en vivo | Hoy el chat consulta cada 6 s con la pantalla abierta. Con la app cerrada depende de los push. |
| Caché sin conexión | Decidir qué datos descifrados se guardan en el teléfono. Guardarlos cifrados con el llavero es posible, pero relaja la promesa de "nada queda en el dispositivo". |
| Widgets de pantalla de inicio | Decidir qué mostrar (saldo, gasto del mes). Depende de la decisión del caché: un widget no puede mostrar datos descifrados sin guardar algo en claro. |
| Suscripción de WhatsApp | El pago es externo (web). Si se quiere pagar desde la app: decidir entre Google Play Billing o un enlace a la web, cumpliendo las reglas de las tiendas. |
| Prueba en teléfono real | Nunca se ejecutó en un dispositivo. Comprobar: ícono, huella/rostro, cámara, compartir archivos, y flujos entre dos cuentas (dar y recibir acceso a un hogar, chats). Ciclo de cuenta: registrarse → cerrar sesión → entrar → recuperar con la frase. |
| Asistente de inicio completo | La web tiene un asistente largo (sueldo, gastos fijos, deudas). La app solo tiene la tarjeta "Primeros pasos". |
| Hoja PDF imprimible de la frase | Menor. Hoy la frase se copia o se anota a mano. |
| Diseño propio de tablet | Hoy en horizontal el contenido se estira a casi todo el ancho. Un diseño de dos paneles (lista y detalle) sería un trabajo aparte. |

## Aprende y Herramientas (v1.3.0)

- **Aprende**: el contenido se pide a `GET /api/learn/content` (público) y se guarda en el teléfono; sin conexión usa lo último guardado o la copia incluida en la app. El progreso va en claro (`GET/PUT /api/me/learning/completed`, tabla `learning_completions`) y sigue a la cuenta en todos los dispositivos.
- **Pendiente en el backend**: aplicar la migración `20261222000000_learning_completions` y desplegar. No pude compilar ni probar el backend aquí (no hay `node_modules`); hasta desplegarlo la app usa su copia local y guarda el progreso solo en el teléfono.
- **Edición sin desplegar**: el contenido vive en la tabla `learn_content` (migración `20261222000100_learn_content`); sin fila se sirve el de `learn-content.ts`. Para cambiarlo: definir `ADMIN_TOKEN` (≥24 caracteres) en el servidor, bajar `GET /api/learn/content`, editar y subir con `mobile/tool/push_learn.sh`. El servidor valida todo el documento (referencias, respuestas, bloques) y rechaza lo inválido. La app y la web móvil lo ven a los pocos minutos. También se edita desde el panel `https://<api>/api/admin/panel` (pestaña Aprende), que además muestra estadísticas de uso y la lista de cuentas.
- **Herramientas**: impuestos de Panamá, interés compuesto, hipoteca, tarjeta de crédito y débito, con las mismas fórmulas que la web (verificadas contra ella). Las tasas de referencia son del 2026-11-27 y se actualizan a mano.
- Sin portar: página Fintech.

## Negocio / plan Emprendedor (v1.4.0)

Ver `docs/negocio.md`. En la app: Ajustes → Negocio (y, una vez activado, también en el menú del Plan). Clientes, cotizaciones y documentos de cobro con PDF para compartir; el cobro registra el ingreso en una cuenta. Importes verificados contra la web (`tool/business_vectors.mjs`) y pedidos validados contra los esquemas reales del backend (`tool/validate_business.mjs`).

- **Backend por desplegar** (migración `20261222000200_business`): hasta entonces Negocio no carga en la app.
- **Sin pantalla de contratar el plan** en la web ni en la app (el cobro no está implementado: `subscription/checkout`). Con `SUBSCRIPTIONS_ENFORCED=true`, hoy solo se puede dar el plan con `dev-activate` en desarrollo.
- Los precios del plan (`$5` / `$50`) son provisionales.
- Falta: respaldo/restauración de las tablas de Negocio, logo en el PDF, cobros parciales y recurrentes.
- No probado en dispositivo.
