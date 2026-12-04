import { isDebtSort, sortDebts, type SortableDebt } from './debt-sort';

const d = (name: string, balance: number, annualRate: number, paymentDay: number | null): SortableDebt => ({ name, balance, annualRate, paymentDay });
const debts = [d('Auto', 8_000, 0.09, 15), d('Tarjeta', 1_200, 0.6, 5), d('Casa', 90_000, 0.07, 28), d('Mamá', 1_200, 0, null)];
const names = (l: SortableDebt[]) => l.map((x) => x.name);

describe('sortDebts', () => {
  it('por saldo, de mayor a menor y de menor a mayor (empates por nombre)', () => {
    expect(names(sortDebts(debts, 'balanceDesc', 1))).toEqual(['Casa', 'Auto', 'Mamá', 'Tarjeta']);
    expect(names(sortDebts(debts, 'balanceAsc', 1))).toEqual(['Mamá', 'Tarjeta', 'Auto', 'Casa']);
  });

  it('por tasa, la más cara primero', () => {
    expect(names(sortDebts(debts, 'rateDesc', 1))).toEqual(['Tarjeta', 'Auto', 'Casa', 'Mamá']);
  });

  it('por próximo pago desde hoy (da la vuelta al mes); sin día, al final', () => {
    expect(names(sortDebts(debts, 'nextPayment', 20))).toEqual(['Casa', 'Tarjeta', 'Auto', 'Mamá']);
  });

  it('no modifica la lista original', () => {
    const copy = [...debts];
    sortDebts(debts, 'balanceDesc', 1);
    expect(debts).toEqual(copy);
  });

  it('valida lo guardado', () => {
    expect(isDebtSort('balanceDesc')).toBe(true);
    expect(isDebtSort('otro')).toBe(false);
  });
});
