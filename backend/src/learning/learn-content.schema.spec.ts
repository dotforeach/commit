import { describe, expect, it } from 'vitest';
import { LEARN_CONTENT } from './learn-content.js';
import { learnContentSchema } from './learn-content.schema.js';

const clone = () => structuredClone(LEARN_CONTENT) as unknown as Record<string, any>;

describe('learnContentSchema', () => {
  it('acepta el contenido incluido en el código', () => {
    expect(learnContentSchema.safeParse(LEARN_CONTENT).success).toBe(true);
  });
  it('rechaza un quiz de un artículo que no existe', () => {
    const c = clone();
    c.quizzes['no-existe'] = c.quizzes[c.articles[0].slug];
    expect(learnContentSchema.safeParse(c).success).toBe(false);
  });
  it('rechaza una respuesta fuera de las opciones y bloques con dos tipos', () => {
    const a = clone();
    a.quizzes[a.articles[0].slug][0].answer = 9;
    expect(learnContentSchema.safeParse(a).success).toBe(false);
    const b = clone();
    b.articles[0].blocks.push({ h: 'x', p: 'y' });
    expect(learnContentSchema.safeParse(b).success).toBe(false);
  });
});
