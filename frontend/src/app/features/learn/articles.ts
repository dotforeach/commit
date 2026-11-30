import type { Article } from './article.model';
import { DEUDAS } from './articles/deudas';
import { INVERSION } from './articles/inversion';
import { PAREJA } from './articles/pareja';
import { PERSONAL } from './articles/personal';
import { DEUDAS_2 } from './articles/deudas-2';
import { INVERSION_2 } from './articles/inversion-2';
import { PAREJA_2 } from './articles/pareja-2';
import { PERSONAL_2 } from './articles/personal-2';

const ORDER = { basico: 0, intermedio: 1, avanzado: 2 } as const;

/** Todos los artículos, de básico a avanzado. */
export const ARTICLES: Article[] = [...PERSONAL, ...PERSONAL_2, ...DEUDAS, ...DEUDAS_2, ...PAREJA, ...PAREJA_2, ...INVERSION, ...INVERSION_2].sort((a, b) => ORDER[a.level] - ORDER[b.level]);

export const articleBySlug = (slug: string) => ARTICLES.find((a) => a.slug === slug);
