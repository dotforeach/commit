import type { QuizQuestion } from './article.model';
import { QUIZ_DEUDAS } from './quizzes/deudas';
import { QUIZ_INVERSION } from './quizzes/inversion';
import { QUIZ_PAREJA } from './quizzes/pareja';
import { QUIZ_PERSONAL } from './quizzes/personal';

/** Quiz de cada artículo, por slug. */
export const QUIZZES: Record<string, QuizQuestion[]> = { ...QUIZ_PERSONAL, ...QUIZ_DEUDAS, ...QUIZ_PAREJA, ...QUIZ_INVERSION };

export const quizFor = (slug: string): QuizQuestion[] => QUIZZES[slug] ?? [];
