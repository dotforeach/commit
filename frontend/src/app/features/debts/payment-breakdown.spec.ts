import { outstandingBalance } from './debt-math';
import { breakdownOf, principalOf } from './payment-breakdown';

describe('desglose de un pago', () => {
  const charges = { interestPart: '22.44', feciPart: '1.36', insurancePart: '5.46' };
  const payment = { amount: '255.71', principalPart: principalOf('255.71', charges), feesPart: null, ...charges };

  it('el capital es lo pagado menos los demás conceptos, sin errores de redondeo', () => {
    expect(payment.principalPart).toBe('226.45');
    expect(principalOf('100', {})).toBe('100');
    expect(principalOf('100', { interestPart: '10', deferredPart: '20.5', lateFeePart: '5', feciPart: null })).toBe('64.5');
  });

  it('solo el capital baja el saldo', () => {
    expect(outstandingBalance('1000', [payment])).toBe('773.55');
  });

  it('suma por concepto, sin los que están en cero; un pago sin desglose es capital', () => {
    const plain = { amount: '10', principalPart: null, interestPart: null, feesPart: null };
    expect(breakdownOf([payment, plain])).toEqual([
      { concept: 'principalPart', amount: '236.45' },
      { concept: 'interestPart', amount: '22.44' },
      { concept: 'feciPart', amount: '1.36' },
      { concept: 'insurancePart', amount: '5.46' },
    ]);
  });
});
