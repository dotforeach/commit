import { outstandingBalance } from './debt-math';
import { breakdownOf, principalOf } from './payment-breakdown';

describe('desglose de un pago', () => {
  const charges = { interestPart: '40', feciPart: '4', insurancePart: '6' };
  const payment = { amount: '300', principalPart: principalOf('300', charges), feesPart: null, ...charges };

  it('el capital es lo pagado menos los demás conceptos, sin errores de redondeo', () => {
    expect(payment.principalPart).toBe('250');
    expect(principalOf('100', {})).toBe('100');
    expect(principalOf('100', { interestPart: '10', deferredPart: '20.5', lateFeePart: '5', feciPart: null })).toBe('64.5');
  });

  it('solo el capital baja el saldo', () => {
    expect(outstandingBalance('1000', [payment])).toBe('750');
  });

  it('suma por concepto, sin los que están en cero; un pago sin desglose es capital', () => {
    const plain = { amount: '10', principalPart: null, interestPart: null, feesPart: null };
    expect(breakdownOf([payment, plain])).toEqual([
      { concept: 'principalPart', amount: '260' },
      { concept: 'interestPart', amount: '40' },
      { concept: 'feciPart', amount: '4' },
      { concept: 'insurancePart', amount: '6' },
    ]);
  });
});
