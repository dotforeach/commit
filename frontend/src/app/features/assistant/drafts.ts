// Propuestas de registro que arma el asistente. Aquí solo se validan: nada se guarda hasta que la
// persona toca «Guardar». Mismas reglas que mobile/lib/data/ai/drafts.dart.
import { compareDecimals, parseDecimalInput } from '../../core/money/decimal';
import type { Account } from '../accounts/account.model';
import type { DocItem } from '../business/business.model';
import { documentTotals } from '../business/business-math';
import type { DebtKind } from '../debts/debt.model';
import { outstandingBalance } from '../debts/debt-math';
import { str, ToolInputError, type FinanceData, type ToolInput } from './tools';

export type DraftKind = 'expense' | 'income' | 'debt' | 'transfer' | 'debtPayment' | 'quote' | 'invoice';
export type DraftStatus = 'pending' | 'saving' | 'saved' | 'discarded';

export const isDocument = (kind: DraftKind) => kind === 'quote' || kind === 'invoice';

export interface DocDraft {
  clientId: string | null;
  clientName: string;
  items: DocItem[];
  dueDate: string | null;
  notes: string;
  terms: string;
}

export interface AiDraft {
  id: number;
  kind: DraftKind;
  amount: string;
  date: string;
  /** Descripción del movimiento, nombre de la deuda o cliente del documento. */
  description: string;
  currency: string;
  status: DraftStatus;
  /** Cuenta del movimiento (en una transferencia, la de origen); en una deuda, donde entró el dinero. */
  accountId: string | null;
  categoryId?: string | null;
  lender?: string | null;
  debtKind?: DebtKind;
  toAccountId?: string | null;
  amountIn?: string | null;
  debtId?: string | null;
  interest?: string | null;
  interestEstimated?: boolean;
  doc?: DocDraft;
  /** Aviso después de guardar o de un fallo. */
  note?: string | null;
}

const DEBT_KINDS: DebtKind[] = ['PERSONAL_LOAN', 'FAMILY_OR_FRIEND', 'CREDIT_CARD_BALANCE', 'CAR_LOAN', 'MORTGAGE', 'TAX', 'OTHER'];

/** Cuenta a la que se puede cargar un movimiento de este tipo. */
export const accountAllows = (a: Account, kind: DraftKind) => !a.archived && a.type !== 'LOAN' && (kind === 'expense' || a.type !== 'CREDIT_CARD');

function byName<T>(items: T[], wanted: string | null, nameOf: (i: T) => string): T | null {
  const w = wanted?.trim().toLowerCase();
  if (!w) return null;
  const exact = items.filter((i) => nameOf(i).toLowerCase() === w);
  if (exact.length === 1) return exact[0];
  const partial = items.filter((i) => nameOf(i).toLowerCase().includes(w));
  return partial.length === 1 ? partial[0] : null;
}

const text = (input: ToolInput, key: string) => str(input, key)?.trim() || null;
const positive = (value: unknown) => {
  const v = parseDecimalInput(String(value ?? ''));
  return v !== null && compareDecimals(v, '0') > 0 ? v : null;
};

function checkedDate(value: string): string {
  const parsed = new Date(`${value}T12:00:00Z`);
  if (!/^\d{4}-\d{2}-\d{2}$/.test(value) || Number.isNaN(parsed.getTime()) || parsed.toISOString().slice(0, 10) !== value) throw new ToolInputError('La fecha debe ser real y con formato YYYY-MM-DD.');
  return value;
}

/** Convierte la llamada del modelo en una propuesta válida, o explica qué falta para que la corrija. */
export function buildDraft(id: number, tool: string, input: ToolInput, data: FinanceData): AiDraft {
  if (tool === 'propose_document') return buildDocument(id, input, data);

  const amount = positive(input['amount']);
  if (!amount) throw new ToolInputError('Falta un monto válido, mayor que cero. Pregúntalo.');
  const date = checkedDate(text(input, 'date') ?? data.today);
  const base = { id, amount, date, status: 'pending' as const };

  if (tool === 'propose_transfer') {
    const open = data.accounts.filter((a) => !a.archived);
    const find = (key: string, what: string) => {
      const a = byName(open, text(input, key), (x) => x.name);
      if (!a) throw new ToolInputError(`Falta saber la cuenta de ${what}. Pregunta cuál de estas: ${open.map((x) => x.name).join(', ')}`);
      return a;
    };
    const from = find('from_account', 'origen'), to = find('to_account', 'destino');
    if (from.id === to.id) throw new ToolInputError('El origen y el destino deben ser cuentas distintas.');
    let amountIn: string | null = amount;
    if (from.currency !== to.currency) {
      amountIn = positive(input['amount_received']);
      if (!amountIn) throw new ToolInputError(`Las monedas son distintas: pregunta cuánto recibe la cuenta de destino en ${to.currency}.`);
    }
    return { ...base, kind: 'transfer', amountIn, description: text(input, 'description') ?? 'Transferencia', currency: from.currency, accountId: from.id, toAccountId: to.id };
  }

  if (tool === 'propose_debt_payment') {
    if (!data.debts) throw new ToolInputError('No se pudieron cargar las deudas.');
    const active = data.debts.filter((d) => d.status === 'ACTIVE');
    const debt = byName(active, text(input, 'debt'), (d) => d.name);
    if (!debt) throw new ToolInputError(active.length ? `Falta saber la deuda. Pregunta cuál de estas: ${active.map((d) => d.name).join(', ')}` : 'No hay deudas activas.');
    const accounts = data.accounts.filter((a) => !a.archived && a.currency === debt.currency);
    const account = byName(accounts, text(input, 'account'), (a) => a.name) ?? (accounts.length === 1 && !text(input, 'account') ? accounts[0] : null);
    if (!account) throw new ToolInputError(`Falta saber de qué cuenta en ${debt.currency} sale. Opciones: ${accounts.map((a) => a.name).join(', ')}`);
    let interest: string | null = null;
    let interestEstimated = false;
    if (input['interest'] !== undefined && input['interest'] !== null) {
      interest = parseDecimalInput(String(input['interest']));
      if (interest === null || compareDecimals(interest, '0') < 0 || compareDecimals(interest, amount) > 0) throw new ToolInputError('El interés no puede ser negativo ni superar el pago.');
    } else {
      // Igual que la pantalla de pago: un mes de interés sobre el saldo, como sugerencia.
      const rate = Number(debt.annualRate ?? NaN);
      const month = ((Number(outstandingBalance(debt.originalAmount, debt.payments)) * rate) / 12).toFixed(2);
      if (Number.isFinite(rate) && Number(month) > 0 && compareDecimals(month, amount) <= 0) {
        interest = month;
        interestEstimated = true;
      }
    }
    return { ...base, kind: 'debtPayment', description: debt.name, currency: debt.currency, accountId: account.id, debtId: debt.id, interest, interestEstimated };
  }

  if (tool === 'propose_debt') {
    const name = text(input, 'name');
    if (!name) throw new ToolInputError('Falta el nombre de la deuda.');
    const currency = (text(input, 'currency') ?? data.baseCurrency).toUpperCase();
    if (!/^[A-Z]{3}$/.test(currency)) throw new ToolInputError('La moneda debe ser un código de 3 letras.');
    let receivedIn: string | null = null;
    if (text(input, 'received_in')) {
      const options = data.accounts.filter((a) => accountAllows(a, 'income') && a.currency === currency);
      const found = byName(options, text(input, 'received_in'), (a) => a.name);
      if (!found) throw new ToolInputError(`No hay una cuenta única en ${currency} con ese nombre. Opciones: ${options.map((a) => a.name).join(', ')}`);
      receivedIn = found.id;
    }
    const kind = text(input, 'debt_kind') as DebtKind;
    return { ...base, kind: 'debt', description: name, currency, accountId: receivedIn, lender: text(input, 'lender'), debtKind: DEBT_KINDS.includes(kind) ? kind : 'PERSONAL_LOAN' };
  }

  const kind = input['kind'];
  if (kind !== 'expense' && kind !== 'income') throw new ToolInputError('"kind" debe ser expense o income.');
  const accounts = data.accounts.filter((a) => accountAllows(a, kind));
  const account = byName(accounts, text(input, 'account'), (a) => a.name) ?? (accounts.length === 1 && !text(input, 'account') ? accounts[0] : null);
  if (!account) throw new ToolInputError(`Falta saber la cuenta. Pregunta cuál de estas: ${accounts.map((a) => a.name).join(', ')}`);
  const categories = data.categories.filter((c) => !c.archived && c.kind === (kind === 'income' ? 'INCOME' : 'EXPENSE'));
  const category = byName(categories, text(input, 'category'), (c) => c.name);
  if (!category && text(input, 'category')) throw new ToolInputError(`No existe esa categoría. Usa una de: ${categories.map((c) => c.name).join(', ')}`);
  return { ...base, kind, description: text(input, 'description') ?? category?.name ?? (kind === 'income' ? 'Ingreso' : 'Gasto'), currency: account.currency, accountId: account.id, categoryId: category?.id ?? null };
}

function buildDocument(id: number, input: ToolInput, data: FinanceData): AiDraft {
  if (!data.allowBusiness) throw new ToolInputError('La persona no permitió usar los documentos de Negocio.');
  const biz = data.business;
  if (!biz) throw new ToolInputError('No se pudo cargar Negocio.');
  const issuer = biz.issuer;
  if (!issuer) throw new ToolInputError('Primero hay que crear el perfil del negocio en la pantalla Negocio.');
  if (!biz.entitled) throw new ToolInputError('El plan Emprendedor no está vigente: no se pueden crear documentos.');
  const kind = input['kind'];
  if (kind !== 'quote' && kind !== 'invoice') throw new ToolInputError('"kind" debe ser quote o invoice.');
  const clientText = text(input, 'client');
  if (!clientText) throw new ToolInputError('Falta el cliente. Pregúntalo.');
  const client = byName(biz.clients, clientText, (c) => c.name);
  const similar = biz.clients.filter((c) => c.name.toLowerCase().includes(clientText.toLowerCase())).map((c) => c.name);
  if (!client && similar.length > 1) throw new ToolInputError(`Hay varios clientes parecidos. Pregunta cuál: ${similar.join(', ')}`);

  const number = (value: unknown, fallback: string, what: string, max?: string) => {
    const n = parseDecimalInput(String(value ?? fallback));
    if (n === null || compareDecimals(n, '0') < 0 || (max && compareDecimals(n, max) > 0)) throw new ToolInputError(`${what} no es válido.`);
    return n;
  };

  const raw = input['items'];
  if (!Array.isArray(raw) || !raw.length) throw new ToolInputError('Falta al menos una línea con descripción y precio. Pregúntalo.');
  const items: DocItem[] = raw.map((line: unknown) => {
    const i = (line && typeof line === 'object' ? line : {}) as ToolInput;
    const description = text(i, 'description');
    if (!description) throw new ToolInputError('Cada línea necesita una descripción.');
    if (i['unit_price'] === undefined || i['unit_price'] === null) throw new ToolInputError(`Falta el precio de "${description}". Pregúntalo.`);
    const quantity = number(i['quantity'], '1', 'La cantidad');
    if (compareDecimals(quantity, '0') === 0) throw new ToolInputError('La cantidad debe ser mayor que cero.');
    return {
      description,
      quantity,
      unitPrice: number(i['unit_price'], '', 'El precio'),
      discountPct: number(i['discount_pct'], '0', 'El descuento', '100'),
      taxPct: number(i['tax_pct'], issuer.defaultTaxPct, 'El impuesto', '100'),
    };
  });
  const currency = (text(input, 'currency') ?? data.baseCurrency).toUpperCase();
  if (!/^[A-Z]{3}$/.test(currency)) throw new ToolInputError('La moneda debe ser un código de 3 letras.');
  const date = checkedDate(text(input, 'date') ?? data.today);
  const later = new Date(`${date}T12:00:00Z`);
  later.setUTCDate(later.getUTCDate() + (kind === 'quote' ? 15 : 30));
  const dueDate = checkedDate(text(input, 'due_date') ?? later.toISOString().slice(0, 10));
  const total = documentTotals(items).total;
  if (compareDecimals(total, '0') <= 0) throw new ToolInputError('El total debe ser mayor que cero.');
  const doc: DocDraft = { clientId: client?.id ?? null, clientName: client?.name ?? clientText, items, dueDate, notes: text(input, 'notes') ?? '', terms: text(input, 'terms') ?? issuer.defaultTerms };
  return { id, kind, amount: total, date, description: doc.clientName, currency, status: 'pending', accountId: null, doc };
}
