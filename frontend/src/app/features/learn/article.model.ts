/** Artículos de "Aprende": contenido estático. El progreso (quiz aprobado) lo lleva LearningProgress. */
export type Level = 'basico' | 'intermedio' | 'avanzado';
export type Topic = 'personal' | 'deudas' | 'pareja' | 'inversion';

export type Block =
  | { h: string }
  | { p: string }
  | { ul: string[] }
  | { ol: string[] }
  /** Recuadro destacado ("La clave"). */
  | { tip: string };

export interface Article {
  slug: string;
  title: string;
  summary: string;
  level: Level;
  topic: Topic;
  /** Artículo con ejemplos de otro país, como referente (por defecto: Panamá). */
  region?: 'AR';
  blocks: Block[];
}

/** Pregunta de selección del quiz de un artículo. */
export interface QuizQuestion {
  q: string;
  options: string[];
  /** Índice de la opción correcta. */
  answer: number;
  /** Por qué es la correcta (se muestra al responder). */
  why: string;
}

/** Para completar un artículo hay que acertar todas las preguntas de su quiz. */
export const QUIZ_LENGTH = 3;

export const LEVELS: Level[] = ['basico', 'intermedio', 'avanzado'];
export const TOPICS: Topic[] = ['personal', 'deudas', 'pareja', 'inversion'];

/** Minutos de lectura (≈ 200 palabras por minuto). */
export function readingMinutes(a: Article): number {
  const text = a.blocks.map((b) => ('h' in b ? b.h : 'p' in b ? b.p : 'tip' in b ? b.tip : 'ul' in b ? b.ul.join(' ') : b.ol.join(' '))).join(' ');
  return Math.max(1, Math.round(text.split(/\s+/).length / 200));
}
