// Lo que el asistente puede consultar. Todo se calcula en el navegador con los datos ya descifrados;
// al modelo solo le llega el resultado de cada consulta. No incluye identificadores, correo ni claves.
// Mismas herramientas que la app (mobile/lib/data/ai/finance_tools.dart y drafts.dart).
import { addDecimals, compareDecimals, negateDecimal } from '../../core/money/decimal';
import type { Account } from '../accounts/account.model';
import type { Budget } from '../budget/budget.model';
import type { BusinessDocument, Client, Issuer } from '../business/business.model';
import { docNumber } from '../business/business.model';
import { documentTotals } from '../business/business-math';
import type { InstallmentPlan } from '../cards/installments.service';
import type { Category } from '../categories/categories.service';
import type { Debt } from '../debts/debt.model';
import { outstandingBalance } from '../debts/debt-math';
import type { Converter } from '../rates/converter';
import type { RecurringRule } from '../recurring/recurring.model';
import type { Asset, Deposit, Goal, InvestmentTrade, ManualPrice } from '../savings/savings.models';
import { computeBalances, isLiability } from '../transactions/ledger';
import { INFLOW_TYPES, type Transaction } from '../transactions/transaction.model';

/** Pedido que no se puede atender (herramienta o argumento inválido): el modelo puede corregirlo. */
export class ToolInputError extends Error {}

export type ToolInput = Record<string, unknown>;

export interface ToolSpec {
  name: string;
  description: string;
  properties?: Record<string, unknown>;
}

const date = { type: 'string', description: 'Fecha YYYY-MM-DD (incluida)' };
const day = { type: 'string', description: 'Fecha YYYY-MM-DD; por defecto hoy' };
const amount = { type: 'number', description: 'Monto positivo' };
const string = { type: 'string' };
const filters = {
  from: date,
  to: date,
  type: { type: 'string', enum: ['income', 'expense', 'transfer', 'adjustment', 'loan'] },
  category: { type: 'string', description: 'Nombre (o parte) de la categoría' },
  account: { type: 'string', description: 'Nombre (o parte) de la cuenta' },
  text: { type: 'string', description: 'Texto a buscar en la descripción o las notas' },
};

export const FINANCE_TOOLS: ToolSpec[] = [
  { name: 'get_overview', description: 'Fecha de hoy, moneda base, cuentas con su saldo actual, categorías, resumen del mes en curso y rango de fechas con movimientos. Úsala primero.' },
  {
    name: 'search_transactions',
    description: 'Lista movimientos que cumplen los filtros, del más reciente al más antiguo, con los totales de TODOS los que coinciden.',
    properties: { ...filters, min_amount: { type: 'number' }, max_amount: { type: 'number' }, sort: { type: 'string', enum: ['date', 'amount'] }, limit: { type: 'integer', description: 'Máximo de filas (1 a 200, por defecto 50)' } },
  },
  { name: 'summarize_transactions', description: 'Totales en moneda base agrupados. Úsala para sumar o comparar en vez de sumar tú. Sin "type" agrupa los gastos.', properties: { ...filters, group_by: { type: 'string', enum: ['category', 'month', 'account', 'description'] } } },
  { name: 'get_budgets', description: 'Presupuesto de un mes: asignado y gastado por categoría.', properties: { month: { type: 'string', description: 'Mes YYYY-MM (por defecto el actual)' } } },
  { name: 'get_debts', description: 'Deudas: saldo, tasa, pago mínimo, día de pago y abonos.' },
  { name: 'get_savings_and_investments', description: 'Metas de ahorro, plazos fijos, inversiones y compras en cuotas.' },
  { name: 'get_recurring', description: 'Ingresos y gastos recurrentes, con la próxima fecha.' },
];

/** Consulta de Negocio: solo se ofrece si la persona lo permitió en la configuración del asistente. */
export const BUSINESS_TOOLS: ToolSpec[] = [
  {
    name: 'get_business',
    description: 'Cotizaciones y documentos de cobro del negocio (no son facturas fiscales), con sus líneas y totales, lo pendiente por cobrar y los nombres de los clientes. Estados: DRAFT borrador, SENT emitido, ACCEPTED aceptada, REJECTED rechazada, PAID pagado, VOID anulado.',
    properties: {
      kind: { type: 'string', enum: ['quote', 'invoice'] },
      status: { type: 'string', enum: ['DRAFT', 'SENT', 'ACCEPTED', 'REJECTED', 'PAID', 'VOID'] },
      client: { type: 'string', description: 'Nombre (o parte) del cliente' },
      from: date,
      to: date,
      limit: { type: 'integer', description: 'Máximo de documentos (1 a 100, por defecto 20)' },
    },
  },
];

/** Propuestas de registro (solo para quien puede escribir en el hogar). Ninguna guarda nada. */
export const PROPOSAL_TOOLS: ToolSpec[] = [
  {
    name: 'propose_movement',
    description: 'Prepara un gasto o un ingreso para que la persona lo confirme. NO lo guarda. Un pago ya hecho con dinero o tarjeta propia es un gasto, no una deuda.',
    properties: { kind: { type: 'string', enum: ['expense', 'income'] }, amount, account: { type: 'string', description: 'Nombre exacto de la cuenta. Si hay varias posibles y no se sabe cuál, pregunta antes.' }, category: { type: 'string', description: 'Nombre de una categoría existente' }, description: string, date: day },
  },
  {
    name: 'propose_debt',
    description: 'Prepara una deuda nueva (dinero que se debe, p. ej. un préstamo) para que la persona la confirme. NO la guarda.',
    properties: {
      name: string,
      amount,
      lender: { type: 'string', description: 'A quién se le debe' },
      debt_kind: { type: 'string', enum: ['PERSONAL_LOAN', 'FAMILY_OR_FRIEND', 'CREDIT_CARD_BALANCE', 'CAR_LOAN', 'MORTGAGE', 'TAX', 'OTHER'] },
      currency: { type: 'string', description: 'Código, p. ej. PAB; por defecto la moneda base' },
      received_in: { type: 'string', description: 'Cuenta donde entró el dinero prestado, solo si entró ahora' },
      date: day,
    },
  },
  {
    name: 'propose_transfer',
    description: 'Prepara una transferencia entre dos cuentas propias para que la persona la confirme. NO la guarda. Pagar la tarjeta de crédito desde el banco es una transferencia a la tarjeta.',
    properties: {
      from_account: { type: 'string', description: 'Nombre exacto de la cuenta de donde sale' },
      to_account: { type: 'string', description: 'Nombre exacto de la cuenta que recibe' },
      amount,
      amount_received: { type: 'number', description: 'Lo que recibe el destino; obligatorio solo si las monedas son distintas' },
      description: string,
      date: day,
    },
  },
  {
    name: 'propose_debt_payment',
    description: 'Prepara un abono (pago) a una deuda que ya existe para que la persona lo confirme. NO lo guarda. Registra a la vez el gasto en la cuenta. Consulta get_debts para el nombre.',
    properties: { debt: { type: 'string', description: 'Nombre exacto de la deuda' }, amount, account: { type: 'string', description: 'Cuenta de donde sale el pago, en la moneda de la deuda' }, interest: { type: 'number', description: 'Parte del pago que es interés; envíala solo si la persona la dice (si no, la app la estima)' }, date: day },
  },
];

export const DOCUMENT_TOOLS: ToolSpec[] = [
  {
    name: 'propose_document',
    description: 'Prepara el borrador de una cotización o documento de cobro para que la persona lo confirme. NO lo guarda ni lo emite. Consulta get_business para los nombres de clientes.',
    properties: {
      kind: { type: 'string', enum: ['quote', 'invoice'] },
      client: { type: 'string', description: 'Nombre del cliente (guardado o nuevo)' },
      items: {
        type: 'array',
        items: {
          type: 'object',
          properties: { description: string, quantity: { type: 'number', description: 'Por defecto 1' }, unit_price: { type: 'number', description: 'Precio unitario antes de impuesto' }, discount_pct: { type: 'number' }, tax_pct: { type: 'number', description: 'Impuesto en %; omítelo para usar el del negocio' } },
          required: ['description', 'unit_price'],
        },
      },
      currency: { type: 'string', description: 'Código; por defecto la moneda base' },
      date: day,
      due_date: { type: 'string', description: 'Vence o válida hasta (YYYY-MM-DD)' },
      notes: string,
      terms: { type: 'string', description: 'Condiciones; omítelas para usar las del negocio' },
    },
  },
];

export interface BusinessData {
  entitled: boolean;
  issuer: Issuer | null;
  clients: Client[];
  documents: BusinessDocument[];
}

/** Foto de los datos descifrados del hogar. `null` significa que no se pudo cargar. */
export interface FinanceData {
  baseCurrency: string;
  today: string;
  accounts: Account[];
  categories: Category[];
  transactions: Transaction[];
  converter: Converter;
  budgets: Budget[] | null;
  debts: Debt[] | null;
  goals: Goal[] | null;
  deposits: Deposit[] | null;
  investments: { assets: Asset[]; prices: ManualPrice[]; trades: InvestmentTrade[] } | null;
  recurring: RecurringRule[] | null;
  installmentPlans: InstallmentPlan[] | null;
  /** La persona permitió que la IA vea y prepare documentos de Negocio. */
  allowBusiness: boolean;
  business: BusinessData | null;
}

const UNAVAILABLE = 'No se pudo cargar; dilo en vez de suponer que no hay nada.';

export function str(input: ToolInput, key: string): string | null {
  const v = input[key];
  if (v === undefined || v === null || v === '') return null;
  if (typeof v !== 'string') throw new ToolInputError(`"${key}" debe ser texto`);
  return v;
}

function dayOf(input: ToolInput, key: string): string | null {
  const v = str(input, key);
  if (v !== null && !/^\d{4}-\d{2}-\d{2}$/.test(v)) throw new ToolInputError(`"${key}" debe tener el formato YYYY-MM-DD`);
  return v;
}

function num(input: ToolInput, key: string): number | null {
  const v = input[key];
  if (v === undefined || v === null) return null;
  if (typeof v !== 'number') throw new ToolInputError(`"${key}" debe ser un número`);
  return v;
}

const sumAll = (list: string[]) => (list.length ? addDecimals(...list) : '0');

export function runTool(data: FinanceData, name: string, input: ToolInput): string {
  const account = (id: string | null | undefined) => data.accounts.find((a) => a.id === id);
  const accountName = (id: string | null | undefined) => account(id)?.name ?? '(cuenta eliminada)';
  const categoryName = (id: string | null | undefined) => data.categories.find((c) => c.id === id)?.name ?? 'Sin categoría';
  const currencyOf = (t: Transaction) => account(t.accountId)?.currency ?? data.baseCurrency;
  const inBase = (value: string, from: string) => (from === data.baseCurrency ? value : data.converter.convert(value, from, data.baseCurrency));
  const inflow = (t: Transaction) => INFLOW_TYPES.has(t.type);
  const kindOf = (t: Transaction) => {
    if (t.loanDebtId) return 'loan';
    if (t.type === 'INCOME') return 'income';
    if (t.type === 'EXPENSE') return 'expense';
    return t.type.startsWith('TRANSFER') ? 'transfer' : 'adjustment';
  };

  /** Totales en moneda base por tipo de movimiento (para no mezclar ingresos con gastos). */
  const totals = (list: Transaction[]) => {
    const sums = new Map<string, string[]>();
    let missing = 0;
    for (const t of list) {
      const v = inBase(t.amount, currencyOf(t));
      if (v === null) {
        missing++;
        continue;
      }
      // Una transferencia son dos patas: se separan entradas y salidas.
      const kind = kindOf(t);
      const key = kind === 'transfer' || kind === 'adjustment' ? `${kind}_${inflow(t) ? 'in' : 'out'}` : kind;
      sums.set(key, [...(sums.get(key) ?? []), v]);
    }
    return { currency: data.baseCurrency, ...Object.fromEntries([...sums].map(([k, v]) => [k, sumAll(v)])), ...(missing ? { left_out_without_exchange_rate: missing } : {}) };
  };

  const filtered = (i: ToolInput) => {
    const from = dayOf(i, 'from'), to = dayOf(i, 'to');
    const type = str(i, 'type');
    const category = str(i, 'category')?.toLowerCase(), acc = str(i, 'account')?.toLowerCase(), text = str(i, 'text')?.toLowerCase();
    const min = num(i, 'min_amount'), max = num(i, 'max_amount');
    return data.transactions.filter(
      (t) =>
        (!from || t.date >= from) &&
        (!to || t.date <= to) &&
        (!type || kindOf(t) === type) &&
        (!category || categoryName(t.categoryId).toLowerCase().includes(category)) &&
        (!acc || accountName(t.accountId).toLowerCase().includes(acc)) &&
        (!text || t.description.toLowerCase().includes(text) || (t.notes?.toLowerCase().includes(text) ?? false)) &&
        (min === null || Number(t.amount) >= min) &&
        (max === null || Number(t.amount) <= max),
    );
  };

  const overview = () => {
    const balances = computeBalances(data.accounts, data.transactions);
    const worth: string[] = [];
    const unconverted: string[] = [];
    for (const a of data.accounts.filter((x) => !x.archived && x.includeInNetWorth)) {
      const v = inBase(balances.get(a.id)!.amount, a.currency);
      if (v === null) unconverted.push(a.name);
      else worth.push(isLiability(a) ? negateDecimal(v) : v);
    }
    const month = data.today.slice(0, 7);
    const sums = { income: [] as string[], expense: [] as string[], borrowed: [] as string[] };
    for (const t of data.transactions.filter((x) => x.date.startsWith(month))) {
      const v = inBase(t.amount, currencyOf(t));
      if (v === null) continue;
      if (t.loanDebtId) sums.borrowed.push(v);
      else if (t.type === 'INCOME') sums.income.push(v);
      else if (t.type === 'EXPENSE') sums.expense.push(v);
    }
    const income = sumAll(sums.income), expense = sumAll(sums.expense), borrowed = sumAll(sums.borrowed);
    const dates = data.transactions.map((t) => t.date).sort();
    const names = (kind: Category['kind']) => data.categories.filter((c) => !c.archived && c.kind === kind).map((c) => c.name);
    return {
      today: data.today,
      base_currency: data.baseCurrency,
      accounts: data.accounts.map((a) => ({ name: a.name, type: a.type, currency: a.currency, balance: balances.get(a.id)!.amount, ...(isLiability(a) ? { balance_is_debt: true } : {}), ...(a.archived ? { archived: true } : {}) })),
      net_worth_from_accounts: sumAll(worth),
      ...(unconverted.length ? { accounts_without_exchange_rate: unconverted } : {}),
      expense_categories: names('EXPENSE'),
      income_categories: names('INCOME'),
      current_month: { income, expense, borrowed, available: addDecimals(income, borrowed, negateDecimal(expense)) },
      transactions: { count: data.transactions.length, ...(dates.length ? { first_date: dates[0], last_date: dates.at(-1) } : {}) },
    };
  };

  const search = () => {
    const list = filtered(input);
    list.sort(str(input, 'sort') === 'amount' ? (a, b) => compareDecimals(b.amount, a.amount) : (a, b) => b.date.localeCompare(a.date));
    const limit = Math.min(200, Math.max(1, Math.trunc(num(input, 'limit') ?? 50)));
    return {
      matches: list.length,
      totals: totals(list),
      returned: Math.min(limit, list.length),
      transactions: list.slice(0, limit).map((t) => ({
        date: t.date,
        type: kindOf(t),
        direction: inflow(t) ? 'in' : 'out',
        amount: t.amount,
        currency: currencyOf(t),
        account: accountName(t.accountId),
        ...(t.categoryId ? { category: categoryName(t.categoryId) } : {}),
        description: t.description,
        ...(t.notes ? { notes: t.notes } : {}),
      })),
    };
  };

  const summarize = () => {
    const by = str(input, 'group_by') ?? 'category';
    const type = str(input, 'type') ?? 'expense';
    const keyOf: Record<string, (t: Transaction) => string> = {
      category: (t) => categoryName(t.categoryId),
      month: (t) => t.date.slice(0, 7),
      account: (t) => accountName(t.accountId),
      description: (t) => t.description.trim(),
    };
    if (!Object.hasOwn(keyOf, by)) throw new ToolInputError(`"group_by" no válido: ${by}`);
    const list = filtered({ ...input, type });
    const groups = new Map<string, Transaction[]>();
    for (const t of list) groups.set(keyOf[by](t), [...(groups.get(keyOf[by](t)) ?? []), t]);
    const rows = [...groups].map(([group, items]) => ({ group, count: items.length, totals: totals(items) }));
    const size = (r: (typeof rows)[number]) => Object.entries(r.totals).reduce((s, [k, v]) => (k === 'currency' || typeof v !== 'string' ? s : s + Number(v)), 0);
    rows.sort(by === 'month' ? (a, b) => a.group.localeCompare(b.group) : (a, b) => size(b) - size(a));
    return { type, group_by: by, matches: list.length, totals: totals(list), groups: rows.slice(0, 100), ...(rows.length > 100 ? { groups_omitted: rows.length - 100 } : {}) };
  };

  const budgets = () => {
    if (!data.budgets) return { error: UNAVAILABLE };
    const month = str(input, 'month') ?? data.today.slice(0, 7);
    const key = (b: Budget) => `${b.year}-${String(b.month).padStart(2, '0')}`;
    const b = data.budgets.find((x) => key(x) === month);
    if (!b) return { month, budget: null, months_with_budget: data.budgets.map(key) };
    // Igual que la pantalla de Presupuesto: gastos del mes en la moneda del presupuesto.
    const spent = new Map<string | null, string[]>();
    for (const t of data.transactions) {
      if (t.type !== 'EXPENSE' || !t.date.startsWith(month) || account(t.accountId)?.currency !== b.currency) continue;
      spent.set(t.categoryId, [...(spent.get(t.categoryId) ?? []), t.amount]);
    }
    return {
      month,
      currency: b.currency,
      method: b.method,
      expected_income: b.expectedIncome,
      items: b.items.map((i) => ({ category: categoryName(i.categoryId), assigned: i.amount, spent: sumAll(spent.get(i.categoryId) ?? []) })),
      spent_outside_budget: sumAll([...spent].filter(([c]) => !b.items.some((i) => i.categoryId === c)).flatMap(([, v]) => v)),
    };
  };

  const debts = () =>
    data.debts
      ? {
          debts: data.debts.map((d) => ({
            name: d.name,
            kind: d.kind,
            status: d.status,
            currency: d.currency,
            original_amount: d.originalAmount,
            balance: outstandingBalance(d.originalAmount, d.payments),
            lender: d.lender,
            annual_rate_fraction: d.annualRate,
            minimum_payment: d.minimumPayment,
            payment_day: d.paymentDay,
            term_months: d.termMonths,
            payments_count: d.payments.length,
            recent_payments: [...d.payments].sort((a, b) => b.date.localeCompare(a.date)).slice(0, 12).map((p) => ({ date: p.date, amount: p.amount })),
          })),
        }
      : { error: UNAVAILABLE };

  const savings = () => ({
    goals: data.goals?.map((g) => ({ name: g.name, kind: g.kind, status: g.status, currency: g.currency, target: g.targetAmount, saved: sumAll(g.contributions.map((c) => c.amount)), target_date: g.targetDate })) ?? UNAVAILABLE,
    fixed_term_deposits: data.deposits?.map((d) => ({ institution: d.institution, status: d.status, currency: d.currency, principal: d.principal, annual_rate_fraction: d.annualRate, start: d.startDate, maturity: d.maturityDate })) ?? UNAVAILABLE,
    investments:
      data.investments?.assets.map((a) => ({
        symbol: a.symbol,
        name: a.name,
        class: a.assetClass,
        currency: a.currency,
        last_price: data.investments!.prices.filter((p) => p.assetId === a.id).sort((x, y) => y.date.localeCompare(x.date))[0]?.price ?? null,
        trades: data.investments!.trades.filter((t) => t.assetId === a.id).map((t) => ({ date: t.date, type: t.type, quantity: t.quantity, unit_price: t.unitPrice, fees: t.fees })),
      })) ?? UNAVAILABLE,
    card_installment_purchases:
      data.installmentPlans?.map((p) => ({
        card: accountName(p.creditCardId),
        description: data.transactions.find((t) => t.id === p.transactionId)?.description ?? null,
        total: p.totalAmount,
        installments_count: p.installmentsCount,
        installments: p.installments.map((i) => ({ month: i.dueMonth.slice(0, 7), amount: i.amount })),
      })) ?? UNAVAILABLE,
  });

  const recurring = () =>
    data.recurring
      ? {
          rules: data.recurring.map((r) => ({
            description: r.description,
            type: r.type,
            amount: r.amount,
            currency: account(r.accountId)?.currency ?? null,
            account: accountName(r.accountId),
            category: r.categoryId ? categoryName(r.categoryId) : null,
            frequency: r.frequency,
            every: r.interval,
            next_date: r.nextRunOn,
            active: r.active,
            is_salary: r.isSalary,
          })),
        }
      : { error: UNAVAILABLE };

  const business = () => {
    const biz = data.business;
    if (!biz) return { error: UNAVAILABLE };
    const kind = str(input, 'kind'), status = str(input, 'status'), client = str(input, 'client')?.toLowerCase();
    const from = dayOf(input, 'from'), to = dayOf(input, 'to');
    const list = biz.documents
      .filter((d) => (!kind || d.kind === (kind === 'quote' ? 'QUOTE' : 'INVOICE')) && (!status || d.status === status) && (!client || d.client.name.toLowerCase().includes(client)) && (!from || d.issueDate >= from) && (!to || d.issueDate <= to))
      .sort((a, b) => b.issueDate.localeCompare(a.issueDate));
    const limit = Math.min(100, Math.max(1, Math.trunc(num(input, 'limit') ?? 20)));
    const sumBy = (test: (d: BusinessDocument) => boolean) => {
      const sums = new Map<string, string[]>();
      for (const d of list.filter(test)) sums.set(d.currency, [...(sums.get(d.currency) ?? []), documentTotals(d.items).total]);
      return Object.fromEntries([...sums].map(([c, v]) => [c, sumAll(v)]));
    };
    return {
      has_business_profile: biz.issuer !== null,
      plan_allows_creating: biz.entitled,
      clients: biz.clients.map((c) => c.name),
      matches: list.length,
      // Sobre todos los que coinciden, por moneda.
      pending_collection: sumBy((d) => d.kind === 'INVOICE' && d.status === 'SENT'),
      collected: sumBy((d) => d.kind === 'INVOICE' && d.status === 'PAID'),
      quotes_awaiting_answer: sumBy((d) => d.kind === 'QUOTE' && d.status === 'SENT'),
      documents: list.slice(0, limit).map((d) => ({
        kind: d.kind === 'QUOTE' ? 'quote' : 'invoice',
        ...(d.number !== null ? { number: docNumber(d.number) } : {}),
        status: d.status,
        issue_date: d.issueDate,
        ...(d.dueDate ? { due_date: d.dueDate } : {}),
        ...(d.paidAt ? { paid_at: d.paidAt } : {}),
        client: d.client.name,
        currency: d.currency,
        total: documentTotals(d.items).total,
        items: d.items.map((i) => ({ description: i.description, quantity: i.quantity, unit_price: i.unitPrice, discount_pct: i.discountPct, tax_pct: i.taxPct })),
        ...(d.notes ? { notes: d.notes } : {}),
      })),
    };
  };

  const tools: Record<string, () => object> = {
    get_overview: overview,
    search_transactions: search,
    summarize_transactions: summarize,
    get_budgets: budgets,
    get_debts: debts,
    get_savings_and_investments: savings,
    get_recurring: recurring,
    ...(data.allowBusiness ? { get_business: business } : {}),
  };
  if (!Object.hasOwn(tools, name)) throw new ToolInputError(`Herramienta desconocida: ${name}`);
  return JSON.stringify(tools[name]());
}
