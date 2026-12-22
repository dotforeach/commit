// Valida los pedidos que arma la app (volcados por test/write_paths_test.dart con CAPTURE_OUT)
// contra los esquemas zod REALES del backend. Uso (con zod y tsx instalados):
//   CAPTURE_OUT=/tmp/bodies.json flutter test test/write_paths_test.dart
//   (cd backend && pnpm install)   &&   npx tsx mobile/tool/validate_bodies.mjs /tmp/bodies.json
import fs from 'node:fs';
import { z } from '../../backend/node_modules/zod/index.js';
import { createTransactionsSchema, updateTransactionsSchema } from '../../backend/src/transactions/transactions.schemas.ts';
import { createAccountSchema } from '../../backend/src/accounts/accounts.schemas.ts';
import { createBudgetSchema, updateBudgetSchema } from '../../backend/src/budgets/budgets.schemas.ts';
import { createDebtSchema, createPaymentSchema } from '../../backend/src/debts/debts.schemas.ts';
import { createRuleSchema, updateRuleSchema, postOccurrencesSchema } from '../../backend/src/recurring/recurring.schemas.ts';
import { createPlanSchema } from '../../backend/src/installments/installments.schemas.ts';
import { createAttachmentSchema } from '../../backend/src/attachments/attachments.schemas.ts';
import { base64Bytes } from '../../backend/src/common/base64.ts';
import { isoDate } from '../../backend/src/common/sync.ts';

// goals.ts importa NestJS: se replica su esquema (backend/src/goals/goals.ts).
const payload = base64Bytes({ min: 1 + 24 + 16, max: 16 * 1024 });
const goalFields = {
  accountId: z.uuid().nullable(), kind: z.enum(['EMERGENCY_FUND', 'SAVINGS_GOAL', 'RETIREMENT']), currency: z.string().min(3).max(10),
  targetDate: isoDate.nullable(), priority: z.int().min(0).max(100), status: z.enum(['ACTIVE', 'ACHIEVED', 'PAUSED', 'CANCELLED']), payload, keyVersion: z.int().positive(),
};

// deposits.ts e investments.ts también importan NestJS: se replican sus esquemas.
const linked = z.object({ id: z.uuid(), categoryId: z.uuid().nullable().default(null), payload, keyVersion: z.int().positive() });
const depFields = { accountId: z.uuid(), currency: z.string().min(3).max(10), rateType: z.enum(['FIXED', 'VARIABLE', 'INDEXED', 'NONE']), startDate: isoDate, maturityDate: isoDate, autoRenew: z.boolean(), payload, keyVersion: z.int().positive() };
const createDeposit = z.object({ id: z.uuid(), ...depFields, transaction: linked.nullable() });
const collectDeposit = z.object({ expectedRevision: z.string().regex(/^\d{1,19}$/), date: isoDate, principal: linked, interest: linked.nullable() });
const assetClass = z.enum(['STOCK', 'CEDEAR', 'BOND', 'ETF', 'MUTUAL_FUND', 'CRYPTO', 'STABLECOIN', 'REAL_ESTATE', 'OTHER']);
const createAsset = z.object({ id: z.uuid(), assetClass, currency: z.string().min(3).max(10), payload, keyVersion: z.int().positive() });
const createPrice = z.object({ id: z.uuid(), assetId: z.uuid(), date: isoDate, payload, keyVersion: z.int().positive() });
const createTrade = z.object({ id: z.uuid(), accountId: z.uuid(), assetId: z.uuid(), type: z.enum(['BUY', 'SELL', 'DIVIDEND', 'INTEREST', 'FEE']), date: isoDate, payload, keyVersion: z.int().positive(), cash: linked.nullable() });
const createGoal = z.object({ id: z.uuid(), ...goalFields });
const createContribution = z.object({ id: z.uuid(), date: isoDate, payload, keyVersion: z.int().positive() });

// rates.controller.ts también importa NestJS: se replican sus esquemas.
const createManualRate = z.object({ id: z.uuid(), base: z.string().trim().toUpperCase().min(3).max(10), quote: z.string().trim().toUpperCase().min(3).max(10), rateType: z.string().trim().min(1).max(20), date: isoDate, payload, keyVersion: z.int().positive() });
const rateSettings = z.object({ usdRateType: z.enum(['official', 'mep', 'blue', 'ccl', 'card', 'crypto', 'wholesale']) });

const { householdId, calls } = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'));
const base = `/api/households/${householdId}`;
const rules = [
  ['POST', `${base}/transactions`, (b) => (b.items.length === 2 ? createTransactionsSchema : createTransactionsSchema)],
  ['PUT', `${base}/transactions`, () => updateTransactionsSchema],
  ['POST', `${base}/accounts`, () => createAccountSchema],
  ['POST', `${base}/budgets`, () => createBudgetSchema],
  ['PUT', new RegExp(`${base}/budgets/.+`), () => updateBudgetSchema],
  ['POST', `${base}/debts`, () => createDebtSchema],
  ['POST', new RegExp(`${base}/debts/.+/payments`), () => createPaymentSchema],
  ['POST', `${base}/recurring-rules`, () => createRuleSchema],
  ['PUT', new RegExp(`${base}/recurring-rules/.+`), () => updateRuleSchema],
  ['POST', new RegExp(`${base}/recurring-rules/.+/occurrences`), () => postOccurrencesSchema],
  ['POST', `${base}/installment-plans`, () => createPlanSchema],
  ['POST', `${base}/deposits`, () => createDeposit],
  ['POST', new RegExp(`${base}/deposits/.+/collect`), () => collectDeposit],
  ['POST', `${base}/investments/assets`, () => createAsset],
  ['POST', `${base}/investments/prices`, () => createPrice],
  ['POST', `${base}/investments/trades`, () => createTrade],
  ['POST', `${base}/attachments`, () => createAttachmentSchema],
  ['POST', `${base}/exchange-rates`, () => createManualRate],
  ['PUT', `${base}/settings`, () => rateSettings],
  ['POST', `${base}/goals`, () => createGoal],
  ['POST', new RegExp(`${base}/goals/.+/contributions`), () => createContribution],
];
let ok = 0, bad = 0;
for (const c of calls) {
  const rule = rules.find(([m, p]) => m === c.method && (typeof p === 'string' ? p === c.path : p.test(c.path)));
  if (!rule) continue;
  const r = rule[2](c.body).safeParse(c.body);
  if (r.success) ok++; else { bad++; console.error('✗', c.method, c.path, JSON.stringify(r.error.issues, null, 1)); }
}
console.log(`${ok} pedidos válidos, ${bad} inválidos`);
process.exit(bad ? 1 : 0);
