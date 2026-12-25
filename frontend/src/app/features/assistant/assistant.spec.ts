import { MAX_TOOL_ROUNDS, newChat, AiError } from './ai-chat';
import { buildDraft } from './drafts';
import { conversationTitle } from './history.service';
import { FINANCE_TOOLS, runTool, ToolInputError, type FinanceData } from './tools';

const account = (id: string, name: string, over: object = {}) => ({ id, name, type: 'BANK', currency: 'PAB', initialBalance: '0', includeInNetWorth: true, archived: false, ...over });
const tx = (id: string, type: string, amount: string, date: string, over: object = {}) => ({ id, type, amount, date, accountId: 'a1', categoryId: 'c1', description: 'Súper', notes: null, loanDebtId: null, ...over });

const data = {
  baseCurrency: 'PAB',
  today: '2026-12-24',
  accounts: [account('a1', 'Banco'), account('a2', 'Tarjeta', { type: 'CREDIT_CARD' }), account('a3', 'Dólares', { currency: 'USD' })],
  categories: [
    { id: 'c1', name: 'Comida', kind: 'EXPENSE', archived: false },
    { id: 'c2', name: 'Salario', kind: 'INCOME', archived: false },
  ],
  transactions: [tx('t1', 'INCOME', '1000', '2026-12-01', { categoryId: 'c2', description: 'Pago' }), tx('t2', 'EXPENSE', '80.50', '2026-12-05'), tx('t3', 'EXPENSE', '19.50', '2026-12-09')],
  converter: { convert: () => null },
  budgets: [],
  debts: [{ id: 'd1', name: 'Préstamo', kind: 'PERSONAL_LOAN', status: 'ACTIVE', currency: 'PAB', originalAmount: '1200', annualRate: '0.12', payments: [] }],
  goals: [],
  deposits: [],
  investments: { assets: [], prices: [], trades: [] },
  recurring: [],
  installmentPlans: [],
  allowBusiness: false,
  business: null,
} as unknown as FinanceData;

const call = (name: string, input: object = {}) => JSON.parse(runTool(data, name, input as never));

describe('asistente: consultas', () => {
  it('resume el mes y suma con decimales exactos', () => {
    expect(call('get_overview').current_month).toEqual({ income: '1000', expense: '100', borrowed: '0', available: '900' });
    expect(call('summarize_transactions').groups).toEqual([{ group: 'Comida', count: 2, totals: { currency: 'PAB', expense: '100' } }]);
    expect(call('search_transactions', { min_amount: 50, type: 'expense' }).matches).toBe(1);
  });

  it('no deja ver Negocio sin permiso y rechaza argumentos inválidos', () => {
    expect(() => call('get_business')).toThrow(ToolInputError);
    expect(() => call('search_transactions', { from: 'ayer' })).toThrow(ToolInputError);
  });
});

describe('asistente: propuestas', () => {
  const draft = (tool: string, input: object) => buildDraft(1, tool, input as never, data);

  it('prepara un gasto y pide lo que falta', () => {
    expect(draft('propose_movement', { kind: 'expense', amount: 12.5, account: 'banco', category: 'comida' })).toMatchObject({ kind: 'expense', amount: '12.5', accountId: 'a1', categoryId: 'c1', date: '2026-12-24', status: 'pending' });
    expect(() => draft('propose_movement', { kind: 'expense', amount: 5 })).toThrow(/cuál de estas/);
    expect(() => draft('propose_movement', { kind: 'expense', amount: -5, account: 'Banco' })).toThrow(ToolInputError);
  });

  it('transferencia entre monedas distintas necesita lo recibido', () => {
    expect(() => draft('propose_transfer', { from_account: 'Banco', to_account: 'Dólares', amount: 10 })).toThrow(/recibe/);
    expect(draft('propose_transfer', { from_account: 'Banco', to_account: 'Tarjeta', amount: 10 })).toMatchObject({ amountIn: '10', toAccountId: 'a2' });
  });

  it('el abono estima un mes de interés', () => {
    expect(draft('propose_debt_payment', { debt: 'préstamo', amount: 100, account: 'Banco' })).toMatchObject({ debtId: 'd1', interest: '12.00', interestEstimated: true });
  });

  it('no prepara documentos sin permiso', () => {
    expect(() => draft('propose_document', {})).toThrow(/no permitió/);
  });

  it('recorta el título de la conversación', () => {
    expect(conversationTitle('a'.repeat(100))).toBe(`${'a'.repeat(80)}…`);
  });
});

const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: { 'content-type': 'application/json' } });
const options = (fetch: typeof globalThis.fetch, model = 'claude-opus-5-6') => ({ apiKey: 'sk-prueba', model, system: 's', tools: FINANCE_TOOLS, fetch });

describe('asistente: proveedores', () => {
  const claudeReply = (content: unknown[], stop: string) => json({ id: 'm', type: 'message', role: 'assistant', model: 'x', content, stop_reason: stop, usage: { input_tokens: 10, output_tokens: 5, cache_read_input_tokens: 2 } });

  it('Claude: ejecuta la herramienta, responde y cuenta los tokens de cada vuelta', async () => {
    const sent: { body: Record<string, unknown>; headers: Headers }[] = [];
    const replies = [claudeReply([{ type: 'tool_use', id: 'u1', name: 'get_debts', input: {} }], 'tool_use'), claudeReply([{ type: 'text', text: 'Debes 1200.' }], 'end_turn')];
    const chat = newChat('claude', options(async (_url, init) => {
      sent.push({ body: JSON.parse(init!.body as string), headers: new Headers(init!.headers) });
      return replies.shift()!;
    }));
    await expect(chat.ask('¿Cuánto debo?', () => '{"ok":1}')).resolves.toBe('Debes 1200.');
    expect(chat.rounds).toEqual([
      { input: 12, output: 5, cached: 2, tools: ['get_debts'] },
      { input: 12, output: 5, cached: 2, tools: [] },
    ]);
    expect(sent[0].headers.get('authorization')).toBe('Bearer sk-prueba');
    expect(sent[0].body['fallbacks']).toBe('default');
    expect(JSON.stringify(sent[1].body['messages'])).toContain('"tool_use_id":"u1"');
  });

  it('Claude: una clave inválida da un mensaje claro y no ensucia el historial', async () => {
    const chat = newChat('claude', options(async () => json({ type: 'error', error: { type: 'authentication_error', message: 'invalid x-api-key' } }, 401)));
    await expect(chat.ask('hola', () => '')).rejects.toThrow('La API key no es válida.');
    expect(chat.history).toHaveLength(0);
  });

  it('OpenRouter: exige retención cero y corta los bucles', async () => {
    let calls = 0;
    let provider: unknown;
    const chat = newChat('openRouter', options(async (_url, init) => {
      calls++;
      provider = JSON.parse(init!.body as string).provider;
      return json({ choices: [{ finish_reason: 'tool_calls', message: { role: 'assistant', content: null, tool_calls: [{ id: 'c', function: { name: 'get_debts', arguments: '{}' } }] } }] });
    }, 'otro/modelo'));
    await expect(chat.ask('hola', () => '{}')).rejects.toBeInstanceOf(AiError);
    expect(calls).toBe(MAX_TOOL_ROUNDS);
    expect(provider).toEqual({ require_parameters: true, zdr: true, data_collection: 'deny' });
  });
});
