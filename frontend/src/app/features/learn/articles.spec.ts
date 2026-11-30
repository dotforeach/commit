import { LEVELS, TOPICS, readingMinutes } from './article.model';
import { ARTICLES, articleBySlug } from './articles';

describe('artículos de Aprendé', () => {
  it('hay 45 (al menos 11 por tema), con slugs únicos y URL-safe', () => {
    expect(ARTICLES).toHaveLength(45);
    for (const topic of TOPICS) expect(ARTICLES.filter((a) => a.topic === topic).length, topic).toBeGreaterThanOrEqual(11);
    const slugs = ARTICLES.map((a) => a.slug);
    expect(new Set(slugs).size).toBe(slugs.length);
    for (const s of slugs) expect(s).toMatch(/^[a-z0-9]+(-[a-z0-9]+)*$/);
  });

  it('cada tema tiene artículos de los tres niveles', () => {
    for (const topic of TOPICS) for (const level of LEVELS) expect(ARTICLES.some((a) => a.topic === topic && a.level === level), `${topic}/${level}`).toBe(true);
  });

  it('todos tienen contenido y tiempo de lectura', () => {
    for (const a of ARTICLES) {
      expect(a.blocks.length).toBeGreaterThan(3);
      expect(readingMinutes(a)).toBeGreaterThanOrEqual(1);
    }
    expect(articleBySlug('fondo-de-emergencia')?.title).toContain('emergencia');
  });
});

import { PLAN_ARTICLE, TIP_ARTICLE } from './links';

describe('enlaces "Leer más"', () => {
  it('todos apuntan a artículos que existen', () => {
    for (const slug of [...Object.values(TIP_ARTICLE), ...Object.values(PLAN_ARTICLE)]) expect(articleBySlug(slug), slug).toBeDefined();
  });
});

import { QUIZ_LENGTH } from './article.model';
import { QUIZZES } from './quizzes';

describe('quiz de cada artículo', () => {
  it('cada artículo tiene su quiz y no sobran quizzes', () => {
    for (const a of ARTICLES) expect(QUIZZES[a.slug]?.length, a.slug).toBe(QUIZ_LENGTH);
    const slugs = new Set(ARTICLES.map((a) => a.slug));
    for (const slug of Object.keys(QUIZZES)) expect(slugs.has(slug), slug).toBe(true);
  });

  it('preguntas bien formadas: 3 o 4 opciones distintas, respuesta válida y explicación', () => {
    for (const [slug, questions] of Object.entries(QUIZZES)) {
      for (const q of questions) {
        const where = `${slug}: ${q.q}`;
        expect(q.options.length, where).toBeGreaterThanOrEqual(3);
        expect(q.options.length, where).toBeLessThanOrEqual(4);
        expect(new Set(q.options).size, where).toBe(q.options.length);
        expect(Number.isInteger(q.answer) && q.answer >= 0 && q.answer < q.options.length, where).toBe(true);
        expect(q.why.length, where).toBeGreaterThan(10);
      }
    }
  });

  it('sin voseo en artículos ni quizzes (trato de tú)', () => {
    const voseo = /\b(tenés|podés|sabés|querés|pagá|ahorrá|revisá|elegí|fijate|ponete)\b/i;
    for (const a of ARTICLES) for (const b of a.blocks) expect(JSON.stringify(b), a.slug).not.toMatch(voseo);
    for (const qs of Object.values(QUIZZES)) for (const q of qs) expect(JSON.stringify(q)).not.toMatch(voseo);
  });
});
