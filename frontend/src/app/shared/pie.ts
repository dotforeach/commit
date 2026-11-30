/**
 * Gráficas de pastel: paleta categórica validada (ranuras 1-6 en orden fijo; nunca cíclica) y
 * agrupación en "Otros" para que nunca haya más de 6 porciones.
 */
export const PIE_COLORS = {
  light: ['#257de0', '#f47230', '#00b894', '#f2a600', '#ee7fac', '#008a17'],
  dark: ['#338ced', '#e76624', '#00a888', '#d28e05', '#e24d8b', '#0aac23'],
  /** "Otros": gris neutro (no es un color de serie). */
  other: { light: '#8c8c8c', dark: '#7a7a7a' },
} as const;

export const MAX_SLICES = 6;

export interface PieSlice {
  label: string;
  value: number;
  /** Índice de color (0-5) o null para "Otros". */
  color: number | null;
  share: number;
}

/**
 * Ordena de mayor a menor, deja las 5 primeras y junta el resto en "Otros" (si hay más de 6).
 * El color sigue a la porción en ese orden: la más grande es siempre la ranura 1.
 */
export function toSlices(items: { label: string; value: number }[], otherLabel: string, max = MAX_SLICES): PieSlice[] {
  const positive = items.filter((i) => i.value > 0).sort((a, b) => b.value - a.value);
  const total = positive.reduce((s, i) => s + i.value, 0);
  if (total === 0) return [];
  const head = positive.length > max ? positive.slice(0, max - 1) : positive;
  const rest = positive.length > max ? positive.slice(max - 1).reduce((s, i) => s + i.value, 0) : 0;
  const slices: PieSlice[] = head.map((i, k) => ({ label: i.label, value: i.value, color: k, share: i.value / total }));
  if (rest > 0) slices.push({ label: otherLabel, value: rest, color: null, share: rest / total });
  return slices;
}
