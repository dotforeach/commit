import { toSlices } from './pie';

describe('porciones de pastel', () => {
  it('ordena de mayor a menor y asigna colores en orden fijo', () => {
    const s = toSlices([{ label: 'B', value: 10 }, { label: 'A', value: 30 }, { label: 'C', value: 0 }], 'Otros');
    expect(s.map((x) => [x.label, x.color])).toEqual([['A', 0], ['B', 1]]);
    expect(s[0].share).toBeCloseTo(0.75);
  });
  it('nunca más de 6: el resto va a "Otros" (gris)', () => {
    const s = toSlices([1, 2, 3, 4, 5, 6, 7, 8].map((v) => ({ label: `c${v}`, value: v })), 'Otros');
    expect(s).toHaveLength(6);
    expect(s.at(-1)).toMatchObject({ label: 'Otros', value: 1 + 2 + 3, color: null });
  });
  it('sin datos no hay porciones', () => {
    expect(toSlices([], 'Otros')).toEqual([]);
  });
});
