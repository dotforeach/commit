import { z } from 'zod';

const slug = z.string().min(1).max(100).regex(/^[a-z0-9-]+$/);
const text = (max: number) => z.string().min(1).max(max);

/** Bloques de un artículo: exactamente una de las claves h, p, tip, ul u ol. */
const block = z.union([
  z.object({ h: text(200) }).strict(),
  z.object({ p: text(4000) }).strict(),
  z.object({ tip: text(2000) }).strict(),
  z.object({ ul: z.array(text(1000)).min(1).max(30) }).strict(),
  z.object({ ol: z.array(text(1000)).min(1).max(30) }).strict(),
]);

const article = z
  .object({
    slug,
    title: text(200),
    summary: text(500),
    level: z.enum(['basico', 'intermedio', 'avanzado']),
    topic: text(40),
    region: text(8).optional(),
    blocks: z.array(block).min(1).max(100),
  })
  .passthrough();

const question = z
  .object({ q: text(500), options: z.array(text(500)).min(2).max(6), answer: z.number().int().min(0), why: text(1000) })
  .refine((q) => q.answer < q.options.length, 'answer fuera de las opciones');

const tip = z.object({ text: text(500), article: slug }).passthrough();

/** Documento completo de Aprende, con sus referencias cruzadas verificadas. */
export const learnContentSchema = z
  .object({
    articles: z.array(article).min(1).max(500),
    quizzes: z.record(slug, z.array(question).min(1).max(10)),
    tips: z.record(z.string(), z.array(tip).max(50)),
    tipArticle: z.record(z.string(), slug),
    planArticle: z.record(z.string(), slug),
  })
  .superRefine((c, ctx) => {
    const slugs = new Set(c.articles.map((a) => a.slug));
    if (slugs.size !== c.articles.length) ctx.addIssue({ code: 'custom', message: 'slugs de artículos repetidos' });
    const missing = (s: string, path: (string | number)[]) => {
      if (!slugs.has(s)) ctx.addIssue({ code: 'custom', path, message: `el artículo "${s}" no existe` });
    };
    for (const k of Object.keys(c.quizzes)) missing(k, ['quizzes', k]);
    for (const [t, list] of Object.entries(c.tips)) list.forEach((x, i) => missing(x.article, ['tips', t, i, 'article']));
    for (const [k, s] of Object.entries(c.tipArticle)) missing(s, ['tipArticle', k]);
    for (const [k, s] of Object.entries(c.planArticle)) missing(s, ['planArticle', k]);
  });

export type LearnContentDoc = z.infer<typeof learnContentSchema>;
