# Graph Report - commit  (2026-12-05)

## Corpus Check
- 472 files · ~240,499 words
- Verdict: corpus is large enough that graph structure adds value.
- Unclassified: 58 file(s) not represented in the graph (top: .scss 27, (none) 16, .bicep 4)

## Summary
- 3350 nodes · 8382 edges · 170 communities (113 shown, 57 thin omitted)
- Extraction: 97% EXTRACTED · 3% INFERRED · 0% AMBIGUOUS · INFERRED: 240 edges (avg confidence: 0.85)
- Token cost: 0 input · 0 output

## Graph Freshness
- Built from commit: `cb6a4ae1`
- Run `git rev-parse HEAD` and compare to check if the graph is stale.
- Run `graphify update .` after code changes (no API cost).

## Community Hubs (Navigation)
- SavingsService
- scripts
- frontend
- src/auth/auth.service.ts
- src/receipts/receipts.service.ts
- savings-page.ts
- RedisRefreshTokenStore
- article.model.ts
- accounts.schemas.ts
- rates.module.ts
- compilerOptions
- buildRegistration
- frontend/package.json
- DebtsService
- backend/package.json
- postgres
- Arquitectura de cifrado (conocimiento cero, modo híbrido)
- RecurringRule
- pq.ts
- members.ts
- backend-dev
- frontend
- environment
- x-backend-env
- frontend-dev
- TransactionsPage
- debt-dialog.ts
- auth.controller.ts
- ReceiptsService
- MembersService
- features/messages/messages.service.ts
- src/transactions/transactions.service.ts
- @nestjs/common
- ProgressController
- deposits.ts
- recommend.ts
- DepositsService
- DepositsService
- src/messages/messages.service.ts
- CurrentUser
- app.config.ts
- recurring.schemas.ts
- card-cycle.ts
- registration.service.ts
- InvestmentsService
- key-vault.service.ts
- plan-engine.ts
- debts-page.ts
- nest-cli.dev.json
- scripts
- home.ts
- .deleteAccount
- debts-page.ts
- HouseholdRatesController
- redis
- budget-dialog.ts
- parseDecimalInput
- AccountService
- reminder-plan.ts
- src/transactions/transactions.service.ts
- account.controller.ts
- RatesPage
- devDependencies
- e2e/helpers.ts
- backend/README.md
- Converter
- debt.model.ts
- src/debts/debts.service.ts
- Commit 🐷
- PushService
- register.ts
- MeResponse
- app.py
- BudgetsService
- @playwright/test
- getSodium
- MessagesService
- registration.service.ts
- savings-math.ts
- ReceiptsService
- ngsw-config.json
- .create
- Recover
- tools-math.ts
- Account
- Facturas por WhatsApp
- CurrenciesController
- getSodium
- AccountService
- @nestjs/throttler
- date-providers.ts
- adminer
- sodium.ts
- Frontend
- pick
- production
- Operación
- services
- session-keys.ts
- .oxlintrc.json
- scan.mjs
- wake-retry.interceptor.ts
- allowBuilds
- member-key.ts
- nest-cli.json
- subset.py
- DataCard
- StatusPage
- AccountSecurityCard
- backup.sh
- allowBuilds
- RedisModule
- .wrapFor
- NewRecoveryPhrase
- FakePush
- Register
- e2e/helpers.ts
- plan.e2e.ts
- landing.ts
- data-card.ts
- libsodium-wrappers-sumo
- ci.yml
- Home
- Arquitectura
- Flujos principales
- Variables de entorno
- RatesService
- recipientFromMember
- ProfileController
- deploy.yml
- with
- env
- Despliegue en Azure
- backend
- steps
- libsodium-wrappers-sumo
- postgres
- with
- staging
- restore.sh
- .save
- frontend
- key-vault.service.ts
- workflow_run
- EsArDateAdapter
- redis
- @angular/material
- PqActivate
- keyFingerprint
- e2e
- EsArDateAdapter
- WhatsappCard
- legacy-account.ts
- debt-sort.ts
- reminder-plan.ts
- smoke.sh
- bootstrap.sh
- deploy.sh
- domains.sh

## God Nodes (most connected - your core abstractions)
1. `@nestjs/common` - 96 edges
2. `@angular/core` - 95 edges
3. `PrismaService` - 82 edges
4. `KeyVaultService` - 67 edges
5. `getSodium()` - 60 edges
6. `@angular/material` - 60 edges
7. `@jsverse/transloco` - 60 edges
8. `parseDecimalInput()` - 57 edges
9. `@angular/common` - 51 edges
10. `@angular/router` - 49 edges

## Surprising Connections (you probably didn't know these)
- `Cifrado poscuántico (híbrido X25519 + ML-KEM-768)` --references--> `PqMigrationService`  [INFERRED]
  docs/arquitectura-cifrado.md → frontend/src/app/core/crypto/pq-migration.service.ts
- `Code scaffolding` --references--> `components`  [INFERRED]
  frontend/README.md → frontend/src/app/core/api/openapi.d.ts
- `optional()` --calls--> `parseDecimalInput()`  [EXTRACTED]
  frontend/src/app/features/savings/dialogs/trade-dialog.ts → frontend/src/app/core/money/decimal.ts
- `NewRecoveryPhrase` --references--> `Identity`  [EXTRACTED]
  frontend/src/app/features/auth/new-recovery-phrase/new-recovery-phrase.ts → frontend/src/app/core/crypto/identity.ts
- `WhatsappClient` --references--> `Env`  [EXTRACTED]
  backend/src/receipts/whatsapp.client.ts → backend/src/config/env.schema.ts

## Import Cycles
- None detected.

## Communities (170 total, 57 thin omitted)

### Community 0 - "SavingsService"
Cohesion: 0.08
Nodes (12): Asset, Contribution, Deposit, DepositPayload, Goal, GoalDraft, GoalPayload, GoalStatus (+4 more)

### Community 1 - "scripts"
Cohesion: 0.18
Nodes (11): scripts, api:types, build, e2e, icons:check, icons:subset, ng, screenshots (+3 more)

### Community 2 - "frontend"
Cohesion: 0.05
Nodes (44): build, serve, test, builder, configurations, defaultConfiguration, options, cli (+36 more)

### Community 3 - "src/auth/auth.service.ts"
Cohesion: 0.08
Nodes (16): RegisterInput, AuthService, JwtAuth, pqKeySignedMessage(), verifyEd25519(), checkWrap(), finalizePq(), RewrapOwnInput (+8 more)

### Community 4 - "src/receipts/receipts.service.ts"
Cohesion: 0.07
Nodes (21): NotificationsModule, ExtractorService, OcrClient, GENERIC_CATEGORIES, money, ReceiptExtraction, receiptExtractionSchema, IncomingMessage (+13 more)

### Community 5 - "savings-page.ts"
Cohesion: 0.12
Nodes (18): CurrenciesService, Currency, fromIsoDate(), monthOf(), formatMoney(), BudgetDialogData, CategoriesService, CategoryDto (+10 more)

### Community 6 - "RedisRefreshTokenStore"
Cohesion: 0.22
Nodes (4): familyRevokedKey(), RedisRefreshTokenStore, tokenKey(), userFamiliesKey()

### Community 7 - "article.model.ts"
Cohesion: 0.12
Nodes (20): FEATURED, FEATURES, Landing, Article, Block, Level, LEVELS, readingMinutes() (+12 more)

### Community 8 - "accounts.schemas.ts"
Cohesion: 0.08
Nodes (18): AccountsController, uuid, accountFields, accountTypeSchema, CreateAccountInput, createAccountSchema, creditCardMessage, creditCardSchema (+10 more)

### Community 9 - "rates.module.ts"
Cohesion: 0.07
Nodes (21): coinGecko, COINS, DOLAR_CASAS, dolarApiItem, FIXED, frankfurter, mid(), PublicRate (+13 more)

### Community 10 - "compilerOptions"
Cohesion: 0.06
Nodes (30): compilerOptions, rootDir, exclude, extends, include, compilerOptions, allowSyntheticDefaultImports, declaration (+22 more)

### Community 11 - "buildRegistration"
Cohesion: 0.08
Nodes (47): directKeySignedMessage(), memberKeyPqSignedMessage(), memberKeySignedMessage(), PrismaService, extractMessages(), KeyUpdateFields, keyUpdateSignedMessage(), lengthPrefixed() (+39 more)

### Community 12 - "frontend/package.json"
Cohesion: 0.06
Nodes (31): dependencies, @angular/cdk@22.3.0, @angular/common@^22.3.0, @angular/compiler@^22.3.0, @angular/core@^22.3.0, @angular/forms@^22.3.0, @angular/material@22.3.0, @angular/platform-browser@^22.3.0 (+23 more)

### Community 13 - "DebtsService"
Cohesion: 0.12
Nodes (4): Debt, DebtDraft, DebtsPage, DebtsService

### Community 14 - "backend/package.json"
Cohesion: 0.03
Nodes (82): author, dependencies, @anthropic-ai/sdk@^1.14.0, bullmq@^6.7.10, cookie-parser@^1.4.7, ioredis@^6.1.0, libsodium-wrappers@^0.8.4, @nestjs/authentication@^0.1.7 (+74 more)

### Community 15 - "postgres"
Cohesion: 0.22
Nodes (9): POSTGRES_DB, POSTGRES_PASSWORD, POSTGRES_USER, environment, image, ports, restart, volumes (+1 more)

### Community 16 - "Arquitectura de cifrado (conocimiento cero, modo híbrido)"
Cohesion: 0.14
Nodes (14): Arquitectura de cifrado (conocimiento cero, modo híbrido), Caché offline, Cifrado poscuántico (híbrido X25519 + ML-KEM-768), Dos secretos por usuario, Excepción: facturas por WhatsApp, Exportar e importar (Ajustes → Tus datos), Flujos, Formato del payload (+6 more)

### Community 17 - "RecurringRule"
Cohesion: 0.07
Nodes (22): addDays(), daysInMonth(), DueOccurrences, dueOccurrences(), firstOccurrence(), format(), Frequency, nextOccurrence() (+14 more)

### Community 18 - "pq.ts"
Cohesion: 0.19
Nodes (13): generatePqKeys(), openPqSeed(), PQ_CIPHERTEXT_BYTES, PQ_PUBLIC_KEY_BYTES, PQ_SEED_BYTES, pqKeySignedMessage(), pqPublicKey(), pqSeedAad() (+5 more)

### Community 19 - "members.ts"
Cohesion: 0.07
Nodes (36): zod@^4.6.7, categorySchema, encryptedPayload, kdfParamsSchema, userKeysSchema, CategoriesController, CategoriesModule, base64Bytes() (+28 more)

### Community 20 - "backend-dev"
Cohesion: 0.15
Nodes (13): depends_on, depends_on, ports, profiles, volumes, profiles, restart, migrate (+5 more)

### Community 21 - "frontend"
Cohesion: 0.20
Nodes (10): condition, backend, BACKEND_HOST, BACKEND_UPSTREAM, depends_on, environment, ports, profiles (+2 more)

### Community 22 - "environment"
Cohesion: 0.17
Nodes (30): environment, environment, ANTHROPIC_API_KEY, APP_URL, AUTH_RATE_LIMIT, CORS_ORIGINS, DATABASE_URL, EXTRACTION_MODEL (+22 more)

### Community 23 - "x-backend-env"
Cohesion: 0.08
Nodes (24): x-backend-env, ANTHROPIC_API_KEY, DATABASE_URL, EXTRACTION_MODEL, JWT_SECRET, MAIL_FROM, OCR_URL, PHONE_HASH_KEY (+16 more)

### Community 24 - "frontend-dev"
Cohesion: 0.19
Nodes (14): build, build, context, target, API_PROXY_TARGET, build, build, depends_on (+6 more)

### Community 25 - "TransactionsPage"
Cohesion: 0.10
Nodes (4): TransactionDialog, LedgerEntry, shiftMonth(), TransactionsPage

### Community 26 - "debt-dialog.ts"
Cohesion: 0.11
Nodes (23): DebtDialog, fractionToPercent(), percentToFraction(), shiftPoint(), Amortization, amortizationSchedule(), frenchPayment(), outstandingBalance() (+15 more)

### Community 27 - "auth.controller.ts"
Cohesion: 0.15
Nodes (13): AuthController, CREDENTIALS_LIMIT, SESSION_LIMIT, Credentials, credentialsSchema, registerSchema, clearDeviceCookie(), clearRefreshCookie() (+5 more)

### Community 28 - "ReceiptsService"
Cohesion: 0.06
Nodes (8): PQ_CIPHERTEXT_BYTES, pqOpenForTests(), pqSeal(), ReceiptsController, WhatsappWebhookController, linkKey(), receiptAad(), ReceiptsService

### Community 29 - "MembersService"
Cohesion: 0.06
Nodes (8): hashToken(), MembersController, MembersService, MessagesController, channel(), MessagesService, onlineKey(), toDto()

### Community 30 - "features/messages/messages.service.ts"
Cohesion: 0.08
Nodes (13): HouseholdPayload, MeHousehold, RegisterRequest, TokenResponse, AuthService, Invitation, MyInvitation, UserSuggestion (+5 more)

### Community 31 - "src/transactions/transactions.service.ts"
Cohesion: 0.13
Nodes (18): Check, clamp01(), ComponentKey, emergencyMonths(), FinanceSnapshot, HealthScore, healthScore(), Level (+10 more)

### Community 32 - "@nestjs/common"
Cohesion: 0.05
Nodes (34): AppModule, TTL, AuthModule, Env, envSchema, CRON_TASKS, CronModule, CronTask (+26 more)

### Community 34 - "deposits.ts"
Cohesion: 0.04
Nodes (48): AccountsModule, toBase64(), encryptedPayload, keyVersion, linkedTransaction, LinkedTransaction, toIsoDate(), DebtsModule (+40 more)

### Community 35 - "recommend.ts"
Cohesion: 0.09
Nodes (18): GenericCategory, InboxReceipt, ReceiptExtraction, mostCommon(), norm(), Reason, RecAccount, RecCategory (+10 more)

### Community 37 - "DepositsService"
Cohesion: 0.14
Nodes (3): DepositsController, DepositsService, dto()

### Community 38 - "src/messages/messages.service.ts"
Cohesion: 0.14
Nodes (16): StoredRecord, conversation, MessagesModule, uuid, conversationSchema, DirectKeyInput, directKeySchema, directWrap (+8 more)

### Community 40 - "app.config.ts"
Cohesion: 0.08
Nodes (13): BudgetsController, uuid, BudgetsModule, budgetFields, CreateBudgetInput, createBudgetSchema, encryptedPayload, itemSchema (+5 more)

### Community 41 - "recurring.schemas.ts"
Cohesion: 0.09
Nodes (12): revision, RecurringController, uuid, coherentMessage, CreateRuleInput, createRuleSchema, encryptedPayload, postOccurrencesSchema (+4 more)

### Community 42 - "card-cycle.ts"
Cohesion: 0.18
Nodes (12): closingDate(), Cycle, cycleFor(), daysIn(), installmentMonths(), iso(), pad(), shift() (+4 more)

### Community 43 - "registration.service.ts"
Cohesion: 0.17
Nodes (12): RegistrationForm, RegistrationService, aeadDecrypt(), aeadEncrypt(), decryptPayload(), encryptPayload(), payloadAad(), openPrivateKeys() (+4 more)

### Community 45 - "key-vault.service.ts"
Cohesion: 0.04
Nodes (61): license, name, packageManager, private, version, App, appConfig, NAV (+53 more)

### Community 46 - "plan-engine.ts"
Cohesion: 0.15
Nodes (11): monthlyRate(), simulatePayoff(), buildPlan(), effectiveRate(), pick(), PlanDebt, PlanInput, PlanResult (+3 more)

### Community 47 - "debts-page.ts"
Cohesion: 0.10
Nodes (35): addDecimals(), fromUnits(), isNegative(), negateDecimal(), normalize(), NUMBER_LOCALE, percentOf(), ratioOf() (+27 more)

### Community 48 - "nest-cli.dev.json"
Cohesion: 0.29
Nodes (6): collection, compilerOptions, deleteOutDir, tsConfigPath, $schema, sourceRoot

### Community 49 - "scripts"
Cohesion: 0.12
Nodes (16): scripts, build, deploy, format, lint, openapi, start, start:debug (+8 more)

### Community 50 - "home.ts"
Cohesion: 0.08
Nodes (4): NetWorthService, NotificationsService, RatesService, HomeReceiptsCard

### Community 52 - "debts-page.ts"
Cohesion: 0.08
Nodes (37): Method, RequestBody, CreateAccount, CreateTransactions, KeyVaultService, todayIso(), HouseholdContextService, ZERO (+29 more)

### Community 54 - "redis"
Cohesion: 0.18
Nodes (14): REDIS_PASSWORD, interval, retries, test, timeout, healthcheck, command, environment (+6 more)

### Community 56 - "parseDecimalInput"
Cohesion: 0.05
Nodes (34): toIsoDate(), compareDecimals(), parseDecimalInput(), toInputValue(), AccountDialog, CARD_NETWORKS, decimal(), ACCOUNT_TYPES (+26 more)

### Community 57 - "AccountService"
Cohesion: 0.24
Nodes (3): AccountService, deviceLabel(), sha256()

### Community 58 - "reminder-plan.ts"
Cohesion: 0.33
Nodes (6): at9(), daysIn(), nextDay(), PlanInput, PlannedReminder, planReminders()

### Community 59 - "src/transactions/transactions.service.ts"
Cohesion: 0.07
Nodes (22): isoDate, SAFE_LAG_MS, syncPage(), SyncQuery, syncQuerySchema, TransactionsController, uuid, CreateTransactionsInput (+14 more)

### Community 60 - "account.controller.ts"
Cohesion: 0.19
Nodes (16): RESEND, STRICT, ChangeEmailInput, changeEmailSchema, ChangePasswordInput, changePasswordSchema, DeleteAccountInput, deleteAccountSchema (+8 more)

### Community 62 - "devDependencies"
Cohesion: 0.11
Nodes (18): devDependencies, @angular/build@^22.3.0, @angular/cli@^22.3.0, @angular/compiler-cli@^22.3.0, jsdom@^31.0.0, openapi-typescript@^7.13.0, @playwright/test@^1.65.1, prettier@^3.8.1 (+10 more)

### Community 63 - "e2e/helpers.ts"
Cohesion: 0.17
Nodes (8): mailLink(), nextIn(), readPhrase(), registerViaUi(), strip(), unlock(), verifyEmail(), safeDay

### Community 64 - "backend/README.md"
Cohesion: 0.18
Nodes (10): Compile and run the project, Deployment, Description, License, Observability, Project setup, Resources, Run tests (+2 more)

### Community 65 - "Converter"
Cohesion: 0.15
Nodes (9): computeNetWorth(), NetWorth, NetWorthItem, round2(), converter, Converter, ConverterOptions, Quote (+1 more)

### Community 67 - "src/debts/debts.service.ts"
Cohesion: 0.09
Nodes (11): DebtsController, uuid, CreateDebtInput, createDebtSchema, CreatePaymentInput, createPaymentSchema, debtFields, encryptedPayload (+3 more)

### Community 68 - "Commit 🐷"
Cohesion: 0.18
Nodes (11): Arquitectura en una imagen, Capturas, Commit 🐷, Contrato de la API, Documentación, Levantar, Licencia, Qué incluye (+3 more)

### Community 69 - "PushService"
Cohesion: 0.12
Nodes (4): RemindersProcessor, PushService, RemindersService, RecoveryReminderService

### Community 71 - "register.ts"
Cohesion: 0.14
Nodes (9): jspdf@4.2.1, ddmmyyyy(), RECOVERY_SHEET_FILENAME, RecoverySheetLabels, recoverySheetPdf(), CURRENCIES, downloadBlob(), differentFrom() (+1 more)

### Community 72 - "MeResponse"
Cohesion: 0.27
Nodes (4): MeResponse, Identity, PqKeys, fromBase64()

### Community 73 - "app.py"
Cohesion: 0.19
Nodes (3): health(), read(), _texts()

### Community 74 - "BudgetsService"
Cohesion: 0.10
Nodes (12): BudgetDialog, BudgetContext, cat(), ctx(), Budget, BudgetDraft, BudgetDto, BudgetItem (+4 more)

### Community 75 - "@playwright/test"
Cohesion: 0.15
Nodes (3): createAccount(), receipt, @playwright/test

### Community 76 - "getSodium"
Cohesion: 0.27
Nodes (8): aad(), directKeySignedMessage(), openDirectKey(), wrapDirectKey(), getXWing(), pqOpen(), pqSeal(), getSodium()

### Community 77 - "MessagesService"
Cohesion: 0.07
Nodes (6): recipientFromMember(), HouseholdPage, HouseholdService, Member, directAad(), MessagesService

### Community 78 - "registration.service.ts"
Cohesion: 0.20
Nodes (18): FAST_KDF, generateIdentity(), sealPrivateKeys(), randomSalt(), WrongRecoveryPhraseError, generateHouseholdKey(), wrapHouseholdKey(), FAST_KDF (+10 more)

### Community 79 - "savings-math.ts"
Cohesion: 0.30
Nodes (11): averageMonthlyExpenses(), cashAmount(), computeHoldings(), daysBetween(), depositProjection(), GoalProgress, goalProgress(), Holding (+3 more)

### Community 81 - "ngsw-config.json"
Cohesion: 0.50
Nodes (3): assetGroups, index, $schema

### Community 82 - ".create"
Cohesion: 0.15
Nodes (5): InstallmentsController, uuid, CreatePlanInput, createPlanSchema, InstallmentsService

### Community 84 - "tools-math.ts"
Cohesion: 0.07
Nodes (35): ACODECO_MAY_2026, BankRate, CARD_RATES, CHECKED_AT, MORTGAGE_RATES, MORTGAGE_SYSTEM_AVERAGE, RateSource, SAVINGS_RULE (+27 more)

### Community 86 - "Account"
Cohesion: 0.16
Nodes (4): Account, AccountDraft, AccountsPage, toDraft()

### Community 87 - "Facturas por WhatsApp"
Cohesion: 0.25
Nodes (8): Componentes, Configurar Meta (WhatsApp Cloud API), Costos aproximados por persona y mes, Cómo se recomienda la cuenta y la categoría, Facturas por WhatsApp, Pendiente, Privacidad: una excepción explícita al conocimiento cero, Probar sin Meta ni IA (desarrollo)

### Community 89 - "getSodium"
Cohesion: 0.15
Nodes (16): DEFAULT_KDF_PARAMS, deriveKeyFromPassphrase(), deriveOnMainThread(), KdfParams, kdfWorker(), pending, concat(), KeyUpdateFields (+8 more)

### Community 91 - "@nestjs/throttler"
Cohesion: 0.13
Nodes (7): @nestjs/terminus@^12.2.0, @nestjs/throttler@^6.8.0, DatabaseHealthIndicator, HealthController, HealthModule, @nestjs/terminus, @nestjs/throttler

### Community 92 - "date-providers.ts"
Cohesion: 0.27
Nodes (5): DATE_PROVIDERS, DEBTS_ROUTES, RECURRING_ROUTES, SAVINGS_ROUTES, TRANSACTIONS_ROUTES

### Community 93 - "adminer"
Cohesion: 0.25
Nodes (8): depends_on, environment, image, ports, profiles, restart, ADMINER_DEFAULT_SERVER, adminer

### Community 95 - "Frontend"
Cohesion: 0.14
Nodes (12): Additional Resources, Building, Code scaffolding, Development server, Frontend, Running end-to-end tests, Running unit tests, components (+4 more)

### Community 96 - "pick"
Cohesion: 0.17
Nodes (6): expense(), newDebt(), pick(), expense(), newRule(), newTransaction()

### Community 97 - "production"
Cohesion: 0.50
Nodes (4): production, name, needs, runs-on

### Community 98 - "Operación"
Cohesion: 0.25
Nodes (8): Entornos, Estado de la infraestructura (`/estado`), Mantener contenidos, Migraciones, Operación, Seguridad operativa, Tests, Íconos

### Community 99 - "services"
Cohesion: 0.10
Nodes (19): image, ports, profiles, restart, name, build, ports, profiles (+11 more)

### Community 100 - "session-keys.ts"
Cohesion: 0.18
Nodes (13): AutoLockService, b64(), cleanupOrphans(), db(), forgetIdentity(), idb(), packIdentity(), persistIdentity() (+5 more)

### Community 101 - ".oxlintrc.json"
Cohesion: 0.29
Nodes (6): env, node, rules, typescript/no-explicit-any, typescript/no-floating-promises, $schema

### Community 102 - "scan.mjs"
Cohesion: 0.29
Nodes (4): files(), manifestPath, root, usedIcons()

### Community 104 - "allowBuilds"
Cohesion: 0.29
Nodes (6): allowBuilds, esbuild, lmdb, msgpackr-extract, @parcel/watcher, packages

### Community 105 - "member-key.ts"
Cohesion: 0.54
Nodes (6): memberKeyPqSignedMessage(), memberKeySignedMessage(), pqWrapAad(), unwrapHouseholdKey(), unwrapHouseholdKeyPq(), wrapHouseholdKeyPq()

### Community 106 - "nest-cli.json"
Cohesion: 0.33
Nodes (5): collection, compilerOptions, deleteOutDir, $schema, sourceRoot

### Community 111 - "backup.sh"
Cohesion: 0.83
Nodes (3): backup.sh script, token(), upload()

### Community 112 - "allowBuilds"
Cohesion: 0.33
Nodes (5): allowBuilds, msgpackr-extract, prisma, @prisma/engines, @scarf/scarf

### Community 125 - "ci.yml"
Cohesion: 0.17
Nodes (11): concurrency, cancel-in-progress, group, jobs, name, on, pull_request, push (+3 more)

### Community 127 - "Arquitectura"
Cohesion: 0.33
Nodes (6): Arquitectura, Backend: módulos, Componentes y despliegue, Decisiones clave, Frontend: áreas, Modelo de datos (simplificado)

### Community 128 - "Flujos principales"
Cohesion: 0.25
Nodes (8): Factura por WhatsApp, Flujos principales, Guardar un movimiento, Ingreso y desbloqueo, Olvidé mi contraseña de ingreso, Recordatorios y Web Push, Sincronización y modo sin conexión, Verificación de correo y bienvenida

### Community 130 - "Variables de entorno"
Cohesion: 0.33
Nodes (6): Base, Correo, Facturas por WhatsApp, OCR e IA, Notificaciones push, Operación interna, Variables de entorno

### Community 135 - "deploy.yml"
Cohesion: 0.18
Nodes (10): concurrency, cancel-in-progress, group, env, IMAGE_TAG, jobs, name, permissions (+2 more)

### Community 136 - "with"
Cohesion: 0.29
Nodes (11): steps, steps, steps, name, run, uses, with, client-id (+3 more)

### Community 137 - "env"
Cohesion: 0.15
Nodes (13): ACR_NAME, ANTHROPIC_API_KEY, BACKUP_AGE_RECIPIENT, DB_PASSWORD, JWT_SECRET, PARAMS, PG_ADMIN_PASSWORD, RG (+5 more)

### Community 138 - "Despliegue en Azure"
Cohesion: 0.20
Nodes (10): Arquitectura, Bajo demanda: qué implica, CI/CD (GitHub Actions), Configuración en GitHub (Settings → Environments), Costo estimado (precios públicos de North Central US), Despliegue en Azure, Detalles de producción, Dominios (+2 more)

### Community 139 - "backend"
Cohesion: 0.25
Nodes (8): env, name, runs-on, AUTH_RATE_LIMIT, DATABASE_URL, JWT_SECRET, REDIS_URL, backend

### Community 140 - "steps"
Cohesion: 0.32
Nodes (8): steps, steps, steps, if, name, run, uses, working-directory

### Community 142 - "postgres"
Cohesion: 0.25
Nodes (8): POSTGRES_DB, POSTGRES_PASSWORD, POSTGRES_USER, env, image, options, ports, postgres

### Community 143 - "with"
Cohesion: 0.25
Nodes (8): with, cache, cache-dependency-path, name, node-version, package_json_file, path, retention-days

### Community 144 - "staging"
Cohesion: 0.29
Nodes (8): name, url, staging, environment, environment, name, needs, runs-on

### Community 146 - ".save"
Cohesion: 0.23
Nodes (4): Transaction, TransactionDto, Page, TransactionsService

### Community 147 - "frontend"
Cohesion: 0.29
Nodes (7): defaults, run, defaults, name, runs-on, frontend, working-directory

### Community 148 - "key-vault.service.ts"
Cohesion: 0.33
Nodes (6): postgres, depends_on, profiles, restart, condition, migrate

### Community 149 - "workflow_run"
Cohesion: 0.33
Nodes (6): on, workflow_dispatch, workflow_run, branches, types, workflows

### Community 151 - "redis"
Cohesion: 0.40
Nodes (5): services, image, options, ports, redis

### Community 152 - "@angular/material"
Cohesion: 0.40
Nodes (5): environment, if, name, runs-on, build

### Community 155 - "e2e"
Cohesion: 0.50
Nodes (4): name, needs, runs-on, e2e

### Community 167 - "bootstrap.sh"
Cohesion: 0.60
Nodes (3): grant(), img(), bootstrap.sh script

## Knowledge Gaps
- **57 thin communities (<3 nodes) omitted from report** — run `graphify query` to explore isolated nodes.

## Suggested Questions
_Questions this graph is uniquely positioned to answer:_

- **Why does `@nestjs/common` connect `@nestjs/common` to `deposits.ts`, `src/auth/auth.service.ts`, `src/debts/debts.service.ts`, `src/receipts/receipts.service.ts`, `src/messages/messages.service.ts`, `accounts.schemas.ts`, `app.config.ts`, `@nestjs/throttler`, `buildRegistration`, `rates.module.ts`, `recurring.schemas.ts`, `backend/package.json`, `src/transactions/transactions.service.ts`, `.create`, `members.ts`, `CurrenciesController`, `auth.controller.ts`, `account.controller.ts`?**
  _High betweenness centrality (0.123) - this node is a cross-community bridge._
- **Should `SavingsService` be split into smaller, more focused modules?**
  _Cohesion score 0.083710407239819 - nodes in this community are weakly interconnected._
- **Why does `@angular/core` connect `key-vault.service.ts` to `savings-page.ts`, `data-card.ts`, `register.ts`, `article.model.ts`, `registration.service.ts`, `frontend/package.json`, `home.ts`, `debts-page.ts`, `tools-math.ts`, `parseDecimalInput`, `debt-dialog.ts`, `date-providers.ts`, `features/messages/messages.service.ts`?**
  _High betweenness centrality (0.066) - this node is a cross-community bridge._
- **Should `frontend` be split into smaller, more focused modules?**
  _Cohesion score 0.046464646464646465 - nodes in this community are weakly interconnected._
- **Why does `zod` connect `members.ts` to `@nestjs/common`, `deposits.ts`, `src/debts/debts.service.ts`, `src/receipts/receipts.service.ts`, `src/messages/messages.service.ts`, `accounts.schemas.ts`, `app.config.ts`, `rates.module.ts`, `recurring.schemas.ts`, `backend/package.json`, `.create`, `src/transactions/transactions.service.ts`, `account.controller.ts`?**
  _High betweenness centrality (0.044) - this node is a cross-community bridge._
- **Should `src/auth/auth.service.ts` be split into smaller, more focused modules?**
  _Cohesion score 0.07767722473604827 - nodes in this community are weakly interconnected._
- **Should `src/receipts/receipts.service.ts` be split into smaller, more focused modules?**
  _Cohesion score 0.06748911465892599 - nodes in this community are weakly interconnected._