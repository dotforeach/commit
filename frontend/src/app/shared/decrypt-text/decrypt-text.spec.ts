import { GLYPHS, revealMs, scrambleFrame } from './decrypt-text';

describe('scrambleFrame', () => {
  it('revela de izquierda a derecha y el resto son símbolos', () => {
    const frame = scrambleFrame('Descifrando', 4, () => 0);
    expect(frame).toBe(`Desc${GLYPHS[0].repeat(7)}`);
  });

  it('mantiene los espacios y el largo', () => {
    const frame = scrambleFrame('tus datos', 0, () => 0.5);
    expect(frame).toHaveLength(9);
    expect(frame[3]).toBe(' ');
    expect([...frame].filter((c) => c !== ' ').every((c) => GLYPHS.includes(c))).toBe(true);
  });

  it('con todo revelado devuelve el texto tal cual', () => {
    expect(scrambleFrame('Datos descifrados', 99)).toBe('Datos descifrados');
  });
});

describe('revealMs', () => {
  it('se ajusta al largo, entre 0,4 y 0,9 s', () => {
    expect(revealMs('ok')).toBe(400);
    expect(revealMs('Descifrando tus datos…')).toBe(22 * 28);
    expect(revealMs('x'.repeat(100))).toBe(900);
  });
});
