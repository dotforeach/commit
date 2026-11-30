import { InvalidBackupError, parseBackup, planImport, sealRows, toPortable, type PortableBackup, type RawBackup } from './backup-codec';

const H1 = '11111111-1111-4111-8111-111111111111';
const H2 = '22222222-2222-4222-8222-222222222222';
const ACC = '0190a000-0000-7000-8000-000000000001';
const CAT_SYS = '0190a000-0000-7000-8000-000000000002';
const CAT_MINE = '0190a000-0000-7000-8000-000000000003';
const TX = '0190a000-0000-7000-8000-000000000004';
const BUDGET = '0190a000-0000-7000-8000-000000000005';
const ITEM = '0190a000-0000-7000-8000-000000000006';
const USER = '0190a000-0000-7000-8000-0000000000aa';
const GLOBAL_ASSET = '0190a000-0000-7000-8000-0000000000bb';
const INV = '0190a000-0000-7000-8000-000000000007';

const backup = (source = H1): PortableBackup => ({
  format: 'commit-backup',
  version: 1,
  app: 'Commit test',
  exportedAt: '2026-11-30T00:00:00.000Z',
  sourceHouseholdId: source,
  baseCurrency: 'USD',
  tables: {
    accounts: [{ id: ACC, ownerUserId: USER, type: 'CHECKING', currency: 'USD', data: { name: 'Banco' } }],
    categories: [
      { id: CAT_SYS, parentId: null, kind: 'EXPENSE', systemKey: 'expense.food', data: { name: 'Comida' } },
      { id: CAT_MINE, parentId: CAT_SYS, kind: 'EXPENSE', systemKey: null, data: { name: 'Mi sub' } },
    ],
    transactions: [{ id: TX, accountId: ACC, categoryId: CAT_MINE, createdById: USER, date: '2026-11-20T00:00:00.000Z', data: { amount: '10' } }],
    budgets: [{ id: BUDGET, year: 2026, month: 11, data: { expectedIncome: '1000' } }],
    budget_items: [{ id: ITEM, budgetId: BUDGET, categoryId: CAT_SYS, data: { amount: '200' } }],
    investment_transactions: [{ id: INV, accountId: ACC, assetId: GLOBAL_ASSET, data: {} }],
  },
});
const empty = (hh: string): RawBackup => ({ format: 'commit-backup-raw', version: 1, householdId: hh, currentKeyVersion: 1, exportedAt: '', tables: {} });

describe('exportar', () => {
  it('cada payload cifrado pasa a data (con su tabla e ID)', async () => {
    const raw: RawBackup = { ...empty(H1), tables: { accounts: [{ id: ACC, type: 'CHECKING', payload: 'cifrado', keyVersion: 1 }] } };
    const seen: string[] = [];
    const p = await toPortable(raw, async (table, id, payload) => (seen.push(`${table}:${id}:${payload}`), { name: 'Banco' }), { app: 'Commit', baseCurrency: 'USD' });
    expect(seen).toEqual([`accounts:${ACC}:cifrado`]);
    expect(p.tables['accounts'][0]).toEqual({ id: ACC, type: 'CHECKING', data: { name: 'Banco' } });
    expect(p.sourceHouseholdId).toBe(H1);
  });
});

describe('leer el archivo', () => {
  it('rechaza lo que no es un respaldo de Commit', () => {
    expect(() => parseBackup('no json')).toThrow(InvalidBackupError);
    expect(() => parseBackup('{"format":"otro"}')).toThrow(InvalidBackupError);
    expect(() => parseBackup(JSON.stringify({ ...backup(), version: 2 }))).toThrow(InvalidBackupError);
    expect(() => parseBackup(JSON.stringify({ ...backup(), tables: { users: [] } }))).toThrow(InvalidBackupError);
    expect(parseBackup(JSON.stringify(backup())).tables['accounts']).toHaveLength(1);
  });
});

describe('planificar la importación', () => {
  it('mismo hogar: conserva los IDs', () => {
    const { tables } = planImport(backup(H1), empty(H1), H1);
    expect(tables['transactions'][0]).toMatchObject({ id: TX, accountId: ACC, categoryId: CAT_MINE });
  });

  it('otro hogar: IDs nuevos deterministas y referencias coherentes; personas y catálogo intactos', () => {
    const a = planImport(backup(H1), empty(H2), H2).tables;
    const b = planImport(backup(H1), empty(H2), H2).tables;
    expect(a).toEqual(b); // importar dos veces no duplica
    const acc = a['accounts'][0];
    const tx = a['transactions'][0];
    expect(acc['id']).not.toBe(ACC);
    expect(tx['accountId']).toBe(acc['id']);
    expect(tx['categoryId']).toBe(a['categories'].find((c) => (c.data as { name: string }).name === 'Mi sub')!['id']);
    expect(tx['createdById']).toBe(USER);
    expect(acc['ownerUserId']).toBe(USER);
    expect(a['investment_transactions'][0]['assetId']).toBe(GLOBAL_ASSET);
  });

  it('reutiliza categorías del sistema y el presupuesto del mes que el destino ya tiene', () => {
    const existing: RawBackup = {
      ...empty(H2),
      tables: {
        categories: [{ id: 'cccccccc-cccc-4ccc-8ccc-cccccccccccc', systemKey: 'expense.food', payload: '', keyVersion: 1 }],
        budgets: [{ id: 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb', year: 2026, month: 11, payload: '', keyVersion: 1 }],
      },
    };
    const { tables, merged } = planImport(backup(H1), existing, H2);
    expect(merged).toBe(2);
    expect(tables['categories'].map((c) => (c.data as { name: string }).name)).toEqual(['Mi sub']);
    expect(tables['categories'][0]['parentId']).toBe('cccccccc-cccc-4ccc-8ccc-cccccccccccc');
    expect(tables['budgets']).toHaveLength(0);
    expect(tables['budget_items'][0]).toMatchObject({ budgetId: 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb', categoryId: 'cccccccc-cccc-4ccc-8ccc-cccccccccccc' });
  });
});

describe('cifrar para el destino', () => {
  it('usa la tabla y el ID de cada fila, y saca data', async () => {
    const rows = await sealRows('credit_cards', [{ accountId: ACC, closingDay: 5, data: { limit: '1' } }], async (table, id) => ({ payload: `${table}:${id}`, keyVersion: 3 }));
    expect(rows).toEqual([{ accountId: ACC, closingDay: 5, payload: `credit_cards:${ACC}`, keyVersion: 3 }]);
  });
});
