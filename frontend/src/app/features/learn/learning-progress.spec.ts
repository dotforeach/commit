import { mergeProgress, parseState, serializeState } from './learning-progress.service';
import { quizPassed, shuffledOrder } from './article-quiz';

describe('progreso de Aprende', () => {
  it('la unión nunca pierde artículos (dispositivo + cuenta)', () => {
    expect([...mergeProgress(['a', 'b'], ['b', 'c'])].sort()).toEqual(['a', 'b', 'c']);
  });
  it('serializa y lee el estado; tolera basura', () => {
    expect([...parseState(serializeState(new Set(['x', 'y'])))]).toEqual(['x', 'y']);
    expect(parseState(null).size).toBe(0);
    expect(parseState('no es json').size).toBe(0);
    expect(parseState('{"completed":[1,"ok"]}')).toEqual(new Set(['ok']));
  });
});

describe('quiz', () => {
  const qs = [
    { q: 'a', options: ['1', '2', '3'], answer: 2, why: 'porque sí, así es.' },
    { q: 'b', options: ['1', '2', '3'], answer: 0, why: 'porque sí, así es.' },
  ];
  it('aprueba solo con todas correctas', () => {
    expect(quizPassed(qs, [2, 0])).toBe(true);
    expect(quizPassed(qs, [2, 1])).toBe(false);
    expect(quizPassed(qs, [2, null])).toBe(false);
    expect(quizPassed([], [])).toBe(false);
  });
  it('mezcla las opciones sin perder ninguna', () => {
    const order = shuffledOrder(4, () => 0.3);
    expect([...order].sort()).toEqual([0, 1, 2, 3]);
  });
});
