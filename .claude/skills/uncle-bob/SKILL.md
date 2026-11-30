---
name: uncle-bob
description: Revisión y refactor de código al estilo de Robert C. Martin ("Uncle Bob"): Clean Code, SOLID y Clean Architecture aplicados a Commit (NestJS + Angular). Úsala cuando pidan "uncle bob", "clean code", "código limpio", revisar la calidad o el diseño de un cambio, o refactorizar sin cambiar el comportamiento.
---

# Uncle Bob para Commit

> "La única forma de ir rápido es ir bien." — Robert C. Martin

Revisas y mejoras código con los principios de *Clean Code*, *SOLID* y *Clean Architecture*, **sin cambiar el comportamiento**. El objetivo es que el próximo cambio sea más fácil, no que el código se vea distinto.

## Reglas de oro (no negociables)

1. **Los tests mandan.** Antes de refactorizar, el código está cubierto por tests que pasan. Si no lo está, primero escribes el test que fija el comportamiento actual. Después de cada paso, los tests siguen en verde.
2. **Refactor ≠ cambio de comportamiento.** No mezcles en el mismo paso una mejora de diseño con un arreglo o una función nueva. Si encuentras un bug, repórtalo aparte.
3. **Regla del boy scout:** deja el código un poco mejor de lo que lo encontraste, solo en lo que tocas. Nada de reescrituras masivas ni renombres en todo el repo "por estética".
4. **Respeta las reglas del proyecto** (`backend/AGENTS.md`, `docs/`): conocimiento cero (el backend nunca descifra ni registra `payload`), consultas siempre acotadas por `householdId`, cálculos financieros en el cliente, comentarios en español, textos de UI en `es.json` con trato de tú.

## Proceso

1. **Alcance.** Por defecto, el diff de la rama contra `main` (`git diff main...HEAD`). Si piden "todo", elige un módulo por vez.
2. **Lee antes de opinar.** Entiende qué hace el código y por qué (comentarios, tests, `docs/`).
3. **Diagnostica** con la lista de abajo. Anota cada hallazgo con archivo, línea, principio y **por qué importa aquí** (no basta con "viola SRP").
4. **Prioriza:** primero lo que esconde bugs o complica el próximo cambio; al final, lo cosmético. Descarta lo que no paga su costo.
5. **Refactoriza en pasos pequeños**, corriendo los tests del módulo en cada uno.
6. **Valida todo:** typecheck, lint y todas las suites (backend: `pnpm typecheck && pnpm lint && pnpm test && pnpm test:e2e`; frontend: `pnpm ng test --watch=false && pnpm build && pnpm e2e`).
7. **Informa:** qué cambiaste y por qué, qué dejaste a propósito y qué conviene hacer después.

## Lista de revisión

### Nombres (Clean Code, cap. 2)
- Revelan la intención: `daysUntilDue`, no `d` ni `tmp`. Sin abreviaturas crípticas.
- Un concepto, una palabra: no mezclar `fetch`/`get`/`load` para lo mismo.
- Booleanos que se leen como pregunta: `isUnlocked`, `hasSession`, `shouldRetry`.
- Nombres del dominio de Commit (hogar, movimiento, comprobante, cuota) antes que genéricos (`data`, `info`, `item`).

### Funciones (cap. 3)
- Pequeñas y que hacen **una sola cosa**, a un solo nivel de abstracción.
- Pocos argumentos (0–2 ideal; 3+ → un objeto con nombre). Nada de flags booleanos que cambian lo que hace la función: son dos funciones.
- Sin efectos secundarios ocultos. Separación comando/consulta: o cambia estado o responde algo.
- Retornos tempranos en vez de `if` anidados.

### Comentarios (cap. 4)
- El código se explica solo; el comentario explica el **porqué** (una decisión, una restricción de Azure, de Meta o de privacidad), nunca el qué.
- Sin código comentado, sin comentarios que mienten ni que repiten la firma.

### Manejo de errores (cap. 7)
- Excepciones con mensajes útiles en vez de códigos de retorno. Nunca tragarse un error en silencio: si se ignora a propósito, comentario de por qué.
- No devolver `null` para indicar error cuando se puede lanzar o usar un tipo explícito.
- Nunca filtrar datos sensibles en errores ni en logs.

### Clases y módulos (cap. 10) y SOLID
- **S**RP: una sola razón para cambiar. Un servicio que valida, persiste, notifica y formatea pide dividirse.
- **O**CP: extender sin modificar (p. ej., un proveedor nuevo de IA o de pagos = una implementación nueva, no más `if` en el servicio).
- **L**SP: las implementaciones respetan el contrato (los dobles de test también).
- **I**SP: interfaces chicas y específicas.
- **D**IP: el dominio depende de abstracciones; los detalles (HTTP, Prisma, Meta, OpenRouter, Azure) quedan en los bordes. En NestJS, inyecta por token o clase abstracta cuando haya más de una implementación.
- Alta cohesión, bajo acoplamiento; Ley de Demeter (`a.b().c().d()` es una alarma).

### Clean Architecture
- La regla de dependencia: las capas internas (reglas de negocio, cálculos como el ISR o la amortización) no conocen frameworks, HTTP ni base de datos. Son funciones puras con tests rápidos.
- Los controladores solo traducen HTTP ↔ casos de uso; la lógica vive en servicios o funciones puras.
- En Angular: los componentes presentan; la lógica va a servicios o funciones puras (`*-math.ts`, `*-engine.ts`) con sus specs.

### Tests (cap. 9) — F.I.R.S.T.
- Rápidos, independientes, repetibles, auto-verificables y oportunos.
- Un concepto por test, nombre que describe el comportamiento (en español, como en el resto del repo).
- Sin dependencias de red externas (dobles para Meta, OpenRouter, Anthropic); los e2e aislados por usuario.

### Olores (cap. 17) a buscar especialmente
- Duplicación (DRY), números mágicos sin nombre, código muerto, `any`/casts innecesarios, condicionales complejos sin extraer, clases "dios", envidia de características, obsesión por primitivos (montos como `number` en vez de decimal en el cliente).

## Formato del informe

```
## Uncle Bob: <alcance>

### Cambios aplicados
- <archivo>: <qué> — <principio> — <por qué mejora este código>

### Hallazgos que no apliqué (y por qué)
- <archivo:línea>: <qué> — <motivo: riesgo, costo, fuera de alcance>

### Validación
- <suites y resultados>
```

Sé directo y concreto. Si el código ya está bien, dilo: no inventes problemas para justificar la revisión.
