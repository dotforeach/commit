import { documentTotals, lineTotals, centsToString, taxByRate, isFilledItem } from './business-math';
import { docNumber, type DocItem } from './business.model';

const item = (over: Partial<DocItem> = {}): DocItem => ({ description: 'Servicio', quantity: '1', unitPrice: '100', discountPct: '0', taxPct: '0', ...over });

describe('importes de un documento', () => {
  it('cantidad × precio, con ITBMS 7 %', () => {
    const t = documentTotals([item({ quantity: '3', unitPrice: '19.99', taxPct: '7' })]);
    expect(t).toEqual({ subtotal: '59.97', discount: '0.00', tax: '4.20', total: '64.17' });
  });

  it('el descuento se aplica antes del impuesto', () => {
    const l = lineTotals(item({ unitPrice: '200', discountPct: '10', taxPct: '7' }));
    expect([l.gross, l.discount, l.net, l.tax, l.total]).toEqual([20000n, 2000n, 18000n, 1260n, 19260n]);
  });

  it('redondea a centavos a la mitad hacia arriba, sin errores de coma flotante', () => {
    // 0.1 + 0.2 y similares: 3 × 0.10 = 0.30 exacto
    expect(documentTotals([item({ quantity: '3', unitPrice: '0.10' })]).total).toBe('0.30');
    // 1.005 × 1 → 1.01 (la mitad sube)
    expect(documentTotals([item({ unitPrice: '1.005' })]).total).toBe('1.01');
    // cantidad fraccionaria: 1.5 horas × 33.33
    expect(documentTotals([item({ quantity: '1.5', unitPrice: '33.33' })]).total).toBe('50.00');
  });

  it('suma varias líneas con tasas distintas y las desglosa', () => {
    const items = [item({ unitPrice: '100', taxPct: '7' }), item({ unitPrice: '50', taxPct: '0' }), item({ unitPrice: '200', taxPct: '7' })];
    expect(documentTotals(items)).toEqual({ subtotal: '350.00', discount: '0.00', tax: '21.00', total: '371.00' });
    expect(taxByRate(items)).toEqual([{ rate: '7', amount: '21.00' }]);
  });

  it('tolera el formato de Panamá y entradas inválidas', () => {
    expect(documentTotals([item({ unitPrice: '1,250.50' })]).total).toBe('1250.50');
    expect(documentTotals([item({ unitPrice: 'abc' })]).total).toBe('0.00');
    expect(documentTotals([]).total).toBe('0.00');
  });

  it('formatea centavos y números de documento', () => {
    expect(centsToString(5n)).toBe('0.05');
    expect(centsToString(-12345n)).toBe('-123.45');
    expect(docNumber(12)).toBe('0012');
    expect(docNumber(null)).toBe('');
  });

  it('una línea vacía no cuenta', () => {
    expect(isFilledItem(item({ description: '  ' }))).toBe(false);
    expect(isFilledItem(item({ unitPrice: '' }))).toBe(false);
    expect(isFilledItem(item())).toBe(true);
  });
});
