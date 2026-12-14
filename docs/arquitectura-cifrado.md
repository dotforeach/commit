# Arquitectura de cifrado (conocimiento cero, modo híbrido)

Objetivo: que nadie fuera del hogar (ni el administrador, ni el dueño del servidor, ni quien robe la base) pueda leer los datos financieros. El modelo es el de Proton en modo "dos contraseñas".

## Dos secretos por usuario

| Secreto | Dónde se usa | ¿Llega al servidor? |
|---|---|---|
| **Contraseña de login** | Autenticación (`@nestjs/authentication`, scrypt) | Sí, por TLS; se guarda solo su hash |
| **Clave de descifrado** | Deriva la clave que abre las claves privadas del usuario | **Nunca** |
| **Frase de recuperación** (24 palabras, BIP39) | Copia alternativa para abrir las claves privadas | **Nunca** (ni por correo); se muestra una sola vez al registrarse o al generar una nueva |

## Jerarquía de claves

```mermaid
flowchart TB
    PW["Clave de descifrado"] -->|"Argon2id (128 MiB, Web Worker)"| KEK["KEK"]
    FR["Frase de recuperación<br/>24 palabras BIP39"] -->|"BLAKE2b"| RK["RK"]
    KEK -->|"abre"| PRIV["Claves privadas de la persona<br/>X25519 + Ed25519"]
    RK -->|"abre (copia alternativa)"| PRIV
    KEK -->|"abre"| SEED["Semilla X-Wing (32 bytes)<br/>X25519 + ML-KEM-768"]
    RK -->|"abre (copia alternativa)"| SEED
    PRIV -.->|"firma la pública X-Wing (Ed25519)"| SEED
    SEED -->|"abre (X-Wing, firma Ed25519 verificada)"| HK["Clave del hogar v1, v2…<br/>256 bits"]
    HK -->|"XChaCha20-Poly1305 + AAD"| PL["payload de cada fila financiera"]
    SEED -->|"abre (X-Wing)"| RC["Comprobantes de facturas<br/>sellados por el servidor"]
    SEED -->|"abre (X-Wing)"| DK["Clave de cada conversación privada"]
```

Cuentas creadas antes del cifrado poscuántico: mientras no completan la migración, las claves de hogar también están envueltas con X25519 (sealed box) y se abren con `PRIV`. Ver *Cifrado poscuántico*.

- Librería: **libsodium** (`libsodium-wrappers-sumo`, carga diferida) en el navegador. Argon2id `crypto_pwhash` (128 MiB, 3 pasadas; el backend exige ≥ 64 MiB), `crypto_box_seal` para envolver claves de hogar, `crypto_sign` para firmar el envoltorio, `crypto_aead_xchacha20poly1305_ietf` para los datos.
- Frase de recuperación: BIP39 en español (`@scure/bip39`, 256 bits). RK = BLAKE2b(entropía, clave = `recoveryKdfSalt`): la frase ya tiene 256 bits, no hace falta un KDF lento. Se aceptan palabras sin tildes.
- Claves privadas cifradas: `boxSecretKey(32) ‖ signSecretKey(64)` con AAD `finanzas:user-keys:v1:passphrase|recovery`. Al abrirlas se verifica que correspondan a las públicas registradas.
- Firma del envoltorio: Ed25519 sobre `"finanzas:member-key:v1:<householdId>:<version>:<userId>:" ‖ wrappedKey` (idéntico en `backend/src/auth/member-key-signature.ts` y `frontend/src/app/core/crypto/member-key.ts`). Si quien envolvió es el propio usuario, el cliente usa su propia clave pública verificada, no la que informa el servidor.
- Los IDs (usuario, hogar, filas) los genera el navegador (UUID v7), porque forman parte del AAD.
- Código: `frontend/src/app/core/crypto/`. Tablas: `user_keys`, `household_keys`, `household_member_keys`, `direct_keys` (ver `backend/prisma/schema.prisma`).

## Cifrado poscuántico (híbrido X25519 + ML-KEM-768)

**Amenaza**: "guardar ahora, descifrar después". Quien copie hoy la base obtiene las claves públicas X25519 y las claves de hogar envueltas con ellas. Una computadora cuántica suficientemente grande (algoritmo de Shor) obtendría la privada X25519 a partir de la pública y, con ella, abriría la clave del hogar y todos los datos. La parte simétrica (XChaCha20-Poly1305 con claves de 256 bits, Argon2id, BLAKE2b) ya resiste: Grover reduce la seguridad a ~128 bits efectivos.

**Qué se usa**: **X-Wing** (`draft-connolly-cfrg-xwing-kem`): un KEM híbrido que combina X25519 y **ML-KEM-768** (FIPS 203). Secreto = SHA3-256(ss_ML-KEM ‖ ss_X25519 ‖ ct_X25519 ‖ pk_X25519 ‖ etiqueta). Para abrir algo hay que romper **los dos**: si se descubre una falla en ML-KEM (es nuevo) quedamos como antes; si llega una computadora cuántica, ML-KEM sigue protegiendo. Implementación: `@noble/post-quantum` (sin auditoría externa publicada ni protección contra canal lateral; lo mitiga el esquema híbrido y que corre en el dispositivo de cada persona). Las pruebas usan los vectores del Apéndice C del borrador (versión 11).

**Sobre**: `0x02 ‖ ct X-Wing (1120) ‖ AEAD` donde AEAD = `0x01 ‖ nonce(24) ‖ XChaCha20-Poly1305`, con el secreto compartido como clave y un AAD que ata el sobre a su uso. Igual en el navegador (`core/crypto/pq.ts`) y en el servidor (`backend/src/common/pq-seal.ts`).

**Claves de cada persona**:
- Par X-Wing desde una **semilla aleatoria de 32 bytes** (nunca derivada de X25519/Ed25519: quien rompiera esas obtendría también esta). Clave pública de 1216 bytes.
- La pública se **firma con la Ed25519** de la persona (`"finanzas:pq-key:v1:<userId>:<keyVersion>:" ‖ pública`). Los demás la verifican con la Ed25519 que ya conocen: **la huella de seguridad no cambia** y el servidor no puede colar una clave X-Wing propia.
- La semilla se guarda sellada con la KEK (`pqEncryptedSeed`) y con la RK (`pqRecoveryEncryptedSeed`), AAD `finanzas:pq-seed:v1:passphrase|recovery`. Al abrirla se comprueba que genere la pública registrada.

**Qué protege**:
| Qué | Formato poscuántico | AAD / firma |
|---|---|---|
| Clave del hogar para cada miembro | `wrappedKeyPq` en `household_member_keys` | AAD `finanzas:member-key:v2:<hogar>:<versión>:<persona>`; firma Ed25519 v2 sobre `"finanzas:member-key:v2:…:" ‖ wrappedKeyPq` |
| Mensajes privados | clave de la conversación (`direct_keys`), mensajes con `keyVersion = 1` | AAD de la clave `finanzas:direct-key:v1:<hogar>:<quien abre>:<la otra persona>`; AAD del mensaje `messages:direct:<id>:<hogar>` |
| Comprobantes de facturas | sellados por el servidor con X-Wing | AAD `finanzas:receipt:v1:<userId>` |

Las firmas siguen siendo Ed25519 (falsificarlas exige la computadora cuántica en el momento del ataque, no sirve hacerlo hacia atrás). Pasar a ML-DSA (FIPS 204) queda para una fase 2.

**Reglas del servidor** (`backend/src/households/member-key-wraps.ts`): según quien recibe, exige el formato que corresponde:
- sin clave X-Wing (no migró): solo el clásico;
- con clave X-Wing pero sin la semilla sellada con la frase: **los dos** (si recuperara con la frase, solo tendría X25519);
- migración completa: solo el poscuántico.

**Migración de cuentas existentes** (`PqMigrationService`):
1. Al desbloquear con la clave de descifrado se genera la clave X-Wing, se firma y se publica con la semilla sellada con la KEK (`PUT /api/me/keys`, firma v2).
2. El navegador vuelve a envolver, para sí, las claves de hogar que ya tiene, en los dos formatos (`PUT /api/me/member-keys`).
3. Un aviso en Inicio pide **una sola vez** la frase de recuperación (`/ajustes/poscuantico`): se verifica que abra las privadas y se sella la semilla con la RK. Con eso la migración está completa y el servidor **borra los envoltorios X25519** de esa persona.
4. Quien administra un hogar lo **rota** cuando todos los miembros activos completaron: lo nuevo queda cifrado con una versión (`household_keys.pqOnly`) que nunca estuvo envuelta solo con X25519.

Cambiar la clave de descifrado o generar una frase nueva vuelve a sellar la semilla (el servidor lo exige). Las cuentas nuevas nacen poscuánticas: semilla sellada con las dos y hogar envuelto solo con X-Wing.

**Límite**: una copia de la base hecha **antes** de que una persona migrara sigue expuesta a un ataque cuántico futuro: tiene el envoltorio X25519 de las versiones de clave de ese momento, y con ellas se cifró lo anterior a la rotación. Cerrarlo del todo requiere volver a cifrar los datos históricos con la clave nueva (fase 2).

## Qué queda en claro y qué se cifra (modo híbrido)

- **En claro**: IDs, relaciones (cuenta, categoría, activo), fechas, tipos y estados, moneda, parámetros estructurales (día de cierre, frecuencia, cantidad de cuotas), `revision`/`deletedAt` para sincronizar. El servidor puede filtrar, paginar y sincronizar con esto.
- **Cifrado** (`payload`): montos, tasas, cantidades, precios, nombres, descripciones, notas, puntaje de salud, nivel e hitos.
- **Lo que el servidor puede inferir** (riesgo aceptado del modo híbrido): cuántos movimientos hay y en qué fechas, de qué tipo, en qué categoría (sin su nombre), qué activos del catálogo público tiene un hogar, y las fechas de vencimientos y recordatorios.
- **Datos públicos** (cotizaciones y precios de mercado del catálogo) se guardan en claro: no son del usuario. El servidor los trae cada hora (BullMQ) del Banco Central Europeo (vía Frankfurter, monedas contra el dólar), CoinGecko (cripto) y DolarApi (dólar en Argentina, como referente regional); el balboa se toma a la par del dólar. A ninguna fuente se le envía ningún dato; el navegador descarga las cotizaciones y convierte localmente. Las cotizaciones propias de un hogar van cifradas y tienen prioridad. La preferencia de tipo de dólar del hogar (`usdRateType`) está en claro: es una preferencia, no un dato financiero.

## Formato del payload

```
payload = version(1 byte) ‖ nonce(24 bytes) ‖ ciphertext+tag
AAD     = "<tabla>:<id>:<householdId>:<keyVersion>"
```

El AAD ata el cifrado a su fila: si el servidor intercambia payloads entre filas u hogares, el descifrado falla. El contenido es JSON; los montos van como string decimal (nunca `number`).

## Flujos

```mermaid
sequenceDiagram
    autonumber
    actor P as Persona
    participant N as Navegador
    participant B as Backend
    P->>N: contraseña de ingreso + clave de descifrado
    N->>N: genera claves X25519/Ed25519, frase de 24 palabras<br/>y la clave del hogar personal
    N->>N: cifra las privadas con la KEK y con la RK<br/>envuelve y firma la clave del hogar
    P->>N: confirma 3 palabras de la frase
    N->>B: públicas + privadas CIFRADAS + sales + clave de hogar envuelta
    Note over B: el servidor nunca recibe la clave de descifrado<br/>ni la frase de recuperación
```

**Registro**: el navegador genera las claves, la frase de recuperación y la clave del hogar personal; envía al servidor solo las claves públicas, las privadas cifradas (con la KEK y con la RK), sales y parámetros de KDF, y la clave del hogar envuelta para el propio usuario. El usuario confirma que guardó la frase.

**Ingreso**: login con contraseña (access token de 15 min en memoria; refresh token rotativo en cookie `HttpOnly`, `SameSite=Strict`, `Path=/api/auth`, guardado en Redis) → `GET /api/me` devuelve `user_keys` cifradas → el usuario ingresa su clave de descifrado → el navegador abre las privadas → abre las claves de sus hogares. Las claves se usan en memoria y nunca se guardan en claro. Para que recargar la pestaña no pida la clave, el par de claves se guarda cifrado en la pestaña (ver *Recargar la pestaña*); al bloquear, cerrar sesión o tras inactividad se borra todo.

**Cambiar la clave de descifrado**: se vuelven a cifrar las privadas (y la semilla X-Wing) con una KEK nueva. Los datos no se tocan.

**Invitar a un miembro**: invitación por email → la persona se registra/acepta → queda `PENDING_KEY` → el próximo admin que abra la app verifica la clave pública del invitado (huella visible) y le envuelve la clave del hogar → `ACTIVE`.

**Quitar un miembro**: se crea una versión nueva de la clave del hogar, envuelta para los que quedan. Lo nuevo se cifra con la versión nueva; lo ya cifrado puede re-cifrarse en segundo plano desde el navegador. (Lo que el ex-miembro ya descargó, inevitablemente, lo conserva.)

**Recuperación**:
1. Con la frase de recuperación: abre las privadas y define una clave de descifrado nueva. No se pierde nada.
2. Sin clave ni frase: el usuario resetea sus claves (`keyVersion + 1`). Sus membresías pasan a `PENDING_KEY` y otro miembro ACTIVE (OWNER/ADMIN) del hogar le vuelve a compartir la clave. **Los hogares donde era el único miembro (incluido el personal) se pierden**: nadie más tenía la clave.

**Frase perdida o expuesta** (*Ajustes → Nueva frase*, `/ajustes/frase`): con la clave de descifrado se abren las privadas, el navegador genera 24 palabras nuevas y vuelve a cifrar las privadas con la nueva RK (sal nueva). Se envía solo `recovery` a `PUT /api/me/keys`, firmado con la clave privada; la frase anterior deja de abrirlas. El usuario confirma 3 palabras antes de activarla. La hoja para imprimir (PDF) se arma en el navegador.

**Recordatorio**: 7 días después del registro (con el correo confirmado) se envía un único correo que invita a revisar que la frase esté guardada o a generar una nueva. **Nunca incluye la frase**: el servidor no la conoce y el correo no es un lugar seguro para guardarla.

**Contraseña de ingreso olvidada**: se restablece con un enlace por correo (1 h, un solo uso) y se cierran todas las sesiones. No afecta los datos: siguen cifrados con la clave de descifrado, que nunca pasa por el servidor. Por eso ningún correo puede devolver el acceso a los datos; para eso existe la frase de recuperación.

**Eliminar la cuenta**: se borra todo lo personal (hogares donde la persona es el único miembro, suscripción, WhatsApp, notificaciones). Si comparte hogares, los datos del hogar quedan para los demás miembros y la cuenta se **anonimiza**: sin correo, nombre, contraseña ni claves privadas cifradas. Se conserva solo su clave pública, porque los demás la necesitan para verificar la firma de las claves del hogar que ella les envolvió.

## Caché offline

Las respuestas de la API se guardan en IndexedDB **tal como llegan, es decir, cifradas**, y se descifran en memoria tras ingresar la clave. Sin conexión, la app abre lo guardado en **modo solo lectura** (lo que se intente guardar sin conexión falla con un aviso; no se encola).

Los movimientos se sincronizan de forma incremental con `GET .../transactions?since=<revision>` y lápidas (`deletedAt`). Como una `revision` de secuencia puede hacerse visible fuera de orden entre transacciones concurrentes, el servidor informa la primera revisión "reciente" de cada página y el cliente no avanza su cursor guardado más allá de ella: esas filas se vuelven a pedir la próxima vez.

La caché se borra al iniciar y al cerrar sesión. Una respuesta pedida antes de cerrar sesión que llega después se descarta (no vuelve a escribir en el dispositivo).

## Recargar la pestaña (F5)

Para no pedir la clave de descifrado en cada recarga, al desbloquear se guarda **solo el par de claves de la persona**, cifrado con AES-GCM usando una llave de WebCrypto **no exportable** (en IndexedDB). El texto cifrado va a `sessionStorage`, que pertenece a esa pestaña y se borra al cerrarla. Al recargar se descifra y se vuelven a abrir y verificar las claves de los hogares (con datos frescos del servidor).

- Se borra al **bloquear**, al **cerrar sesión** y por **inactividad**. Si el tiempo de bloqueo automático pasó desde la última actividad, no se restaura.
- Otra pestaña, una ventana nueva o el navegador reabierto **piden la clave**.
- Límite: un script malicioso ejecutándose en el sitio podría usar esa llave mientras la pestaña está abierta, igual que podría leer las claves de la memoria. No agrega exposición frente a quien no tiene acceso al navegador desbloqueado.

## Recordatorios

El navegador agenda `reminders` con `remindAt` en claro y el texto cifrado. Un job de BullMQ crea, a esa hora, una `notification` por miembro activo con el mismo payload cifrado. El servidor conoce cuándo, no qué ni cuánto.

**Web Push** (implementado): con la app cerrada, el servidor envía una notificación push genérica ("Tienes un recordatorio"), sin datos financieros; el detalle se descifra al abrir la app. Un job de BullMQ revisa cada minuto los recordatorios vencidos y los reclama con `FOR UPDATE SKIP LOCKED` (nunca se disparan dos veces). El navegador programa los recordatorios de los próximos 35 días (vencimientos de tarjeta, cuotas, plazos fijos y recurrentes a confirmar) sin duplicarlos.

## Excepción: facturas por WhatsApp

Es la única función donde un dato del usuario se procesa en el servidor, y es **opcional, con consentimiento explícito**:

- La foto la ven **Meta** (es su plataforma) y nuestro **servidor**, que la procesa en memoria y la **descarta**.
- Con el OCR propio, a la **IA le llega solo el texto**, no la foto.
- El resultado se guarda **sellado** con la clave pública X-Wing de la persona (poscuántico; si todavía no completó la migración, con `crypto_box_seal` y su X25519): desde ese momento, ni el servidor puede leerlo. Solo la clave privada, en el navegador, lo abre.
- Del número de WhatsApp se guarda solo un **HMAC**; la vinculación usa un código de un solo uso.
- La recomendación de cuenta y categoría se calcula en el navegador.

Detalle completo en [facturas-whatsapp.md](facturas-whatsapp.md).

## Lo que el cifrado NO protege

- **Código del cliente**: el servidor entrega el JavaScript que cifra. Un servidor comprometido podría servir código malicioso. Mitigaciones: CSP estricta, Subresource Integrity, builds reproducibles y, a futuro, app de escritorio/móvil firmada.
- **Metadatos** listados arriba (modo híbrido).
- **Dispositivo comprometido**: con malware en el equipo del usuario, nada de esto alcanza.

Como segunda capa, el disco del servidor de producción debe estar cifrado (configuración del hosting).


## Exportar e importar (Ajustes → Tus datos)

El respaldo respeta el conocimiento cero de punta a punta:

1. `GET /api/households/:id/backup` devuelve las filas del hogar **cifradas** (columnas en claro permitidas + `payload` + `keyVersion`). El servidor no abre nada.
2. El navegador descifra cada `payload` con la clave del hogar (el par tabla + ID es el dato asociado) y arma un JSON portable (`format: "commit-backup"`, `version: 1`). Excel y PDF se generan con ese JSON en el mismo navegador; si se piden varios formatos, van en un ZIP.
3. Al importar (solo JSON), el navegador vuelve a cifrar cada fila con la clave del hogar **destino** y la envía por tablas, en orden de dependencias, a `POST /api/households/:id/backup/restore`.

Reglas de la importación:

- **Mismo hogar**: se conservan los IDs; lo que ya existe se omite (`skipDuplicates`).
- **Otro hogar**: cada ID pasa a un UUID v5 derivado del original y del hogar destino (determinista: importar dos veces no duplica).
- Categorías del sistema (por `systemKey`), presupuestos (por año y mes) y resúmenes de tarjeta (por tarjeta y cierre) que el destino ya tiene se reutilizan.
- El servidor valida columnas, la versión de clave vigente y que toda referencia exista **en el mismo hogar**; las personas que no son miembros del destino pasan a ser quien importa.
- Los archivos exportados contienen los datos **sin cifrar**: la app lo advierte.


## Comprobantes adjuntos

PDF o imágenes (hasta 5 MB) de un movimiento o de una deuda. El navegador cifra el nombre y el contenido con la clave del hogar (mismo formato del payload; el dato asociado ata cada archivo a su fila). El servidor guarda bytes opacos y solo ve el tamaño y a qué registro pertenece.

- El tipo se decide por el contenido del archivo y, al abrirlo, solo se usa uno de la lista permitida: nunca HTML ni SVG.
- Borrar el movimiento o la deuda borra sus archivos de la base (trigger).
- Límites: 10 por registro y 200 MB por hogar.
- No se incluyen en la exportación de datos.

## Mensajes entre miembros

- **Chat del hogar**: cada mensaje se cifra con la clave del hogar (XChaCha20-Poly1305), con el dato asociado `messages` + ID del mensaje + hogar + versión de clave. Quien sale del hogar deja de leer lo nuevo cuando se rota la clave, y el servidor deja de entregarle mensajes en cuanto deja de ser miembro activo.
- **Privados (1 a 1)**: con la **clave de la conversación** (32 bytes al azar), que genera quien escribe primero y envuelve con X-Wing para sí y para la otra persona (con su clave X-Wing verificada por su Ed25519), firmando las dos copias (`direct_keys`). Si las dos escriben a la vez, vale la que quedó guardada. Si alguna de las dos todavía no tiene clave X-Wing, se usa `crypto_box` (X25519 + XSalsa20-Poly1305) entre las dos claves, como los mensajes anteriores. Solo esas dos personas lo abren (ni el resto del hogar). El texto cifrado incluye el ID del mensaje, quién lo envía y a quién, y el navegador descarta un mensaje cuyo sobre no coincide (no se puede reusar en otra conversación).
- El servidor guarda y reparte el contenido cifrado (SSE para la conversación abierta, aviso push genérico "te escribió" sin texto para quien no tiene la app abierta). Nunca lo abre ni lo registra.
- **Nombre de usuario**: público para quien busca solo si la persona eligió aparecer en búsquedas; la búsqueda nunca devuelve emails. Al invitar por @usuario el servidor resuelve el email internamente y quien invita no lo ve.
