import type { RecurringRule } from './recurring.model';
import { currentSalary, isValidSchedule, monthlyNet, presetOf, splitSalary } from './salary-schedule';

describe('sueldo: mensual o quincenal', () => {
  it('mensual: un solo cobro con el monto completo', () => {
    expect(splitSalary('1200.00', { kind: 'monthly', day: 30 })).toEqual([{ dayOfMonth: 30, amount: '1200', part: 'single' }]);
  });
  it('quincenal: dos cobros que suman exactamente el sueldo (centavo impar a la segunda)', () => {
    const parts = splitSalary('866.93', { kind: 'biweekly', days: [30, 15] });
    expect(parts).toEqual([
      { dayOfMonth: 15, amount: '433.46', part: 'first' },
      { dayOfMonth: 30, amount: '433.47', part: 'second' },
    ]);
  });
  it('valida los días', () => {
    expect(isValidSchedule({ kind: 'monthly', day: 0 })).toBe(false);
    expect(isValidSchedule({ kind: 'biweekly', days: [15, 15] })).toBe(false);
    expect(isValidSchedule({ kind: 'biweekly', days: [10, 25] })).toBe(true);
  });
  it('reconoce los presets', () => {
    expect(presetOf([30, 15])).toBe('15-30');
    expect(presetOf([10, 25])).toBe('10-25');
    expect(presetOf([5, 20])).toBe('custom');
  });
});

describe('sueldo: descuentos de ley', () => {
  it('ya neto: se registra tal cual', () => {
    expect(monthlyNet('1,000', false)).toBe('1000');
  });
  it('bruto: SS 9.75 %, SE 1.25 % e ISR (como la calculadora de impuestos)', () => {
    expect(monthlyNet('1,000', true)).toBe('866.92');
    expect(monthlyNet('600', true)).toBe('534');
  });
  it('vacío o cero no es válido', () => {
    expect(monthlyNet('', true)).toBeNull();
    expect(monthlyNet('0', false)).toBeNull();
  });
});

describe('sueldo ya configurado', () => {
  const rule = (over: Partial<RecurringRule>): RecurringRule =>
    ({ id: 'r', accountId: 'acc', categoryId: null, type: 'INCOME', frequency: 'MONTHLY', interval: 1, dayOfMonth: 15, startDate: '2026-11-01', endDate: null, nextRunOn: '2026-12-15', autoPost: true, isSalary: true, active: true, revision: '1', amount: '500.00', description: 'Sueldo', ...over }) as RecurringRule;
  it('dos reglas de sueldo = quincenal, con el total', () => {
    const s = currentSalary([rule({ id: 'a', dayOfMonth: 30 }), rule({ id: 'b', dayOfMonth: 15 }), rule({ id: 'c', isSalary: false, amount: '99.00' })]);
    expect(s).toMatchObject({ monthlyNet: '1000', schedule: { kind: 'biweekly', days: [15, 30] }, accountId: 'acc' });
  });
  it('una regla = mensual; ninguna = null; las pausadas no cuentan', () => {
    expect(currentSalary([rule({ dayOfMonth: 1 })])?.schedule).toEqual({ kind: 'monthly', day: 1 });
    expect(currentSalary([rule({ active: false })])).toBeNull();
  });
});
