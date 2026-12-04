/** Textos de la hoja (vienen de Transloco: el PDF se arma sin acceso al DOM de la app). */
export interface RecoverySheetLabels {
  title: string;
  subtitle: string;
  account: string;
  generated: string;
  howTitle: string;
  how: string[];
  footer: string;
}

/** dd/mm/aaaa, como en el resto de la app (el locale es-PA de ICU usa mm/dd). */
const ddmmyyyy = (d: Date) =>
  `${String(d.getDate()).padStart(2, '0')}/${String(d.getMonth() + 1).padStart(2, '0')}/${d.getFullYear()}`;

export const RECOVERY_SHEET_FILENAME = 'commit-frase-de-recuperacion.pdf';

/**
 * Hoja de recuperación para imprimir: las 24 palabras numeradas en 3 columnas e instrucciones.
 * Se genera en el navegador; la frase nunca sale del dispositivo.
 */
export async function recoverySheetPdf(
  words: string[],
  who: { displayName: string; email: string },
  l: RecoverySheetLabels,
  date = new Date(),
): Promise<Blob> {
  const { jsPDF } = await import('jspdf');
  const doc = new jsPDF({ unit: 'pt', format: 'a4' });
  const width = doc.internal.pageSize.getWidth();
  const margin = 48;
  let y = margin;

  doc.setFont('helvetica', 'bold').setFontSize(20).setTextColor(20).text(l.title, margin, (y += 8));
  doc.setFont('helvetica', 'normal').setFontSize(11).setTextColor(90);
  y += 18;
  for (const line of doc.splitTextToSize(l.subtitle, width - margin * 2) as string[]) doc.text(line, margin, (y += 14));
  y += 10;
  doc.setFontSize(10).text(`${l.account}: ${who.displayName} · ${who.email}`, margin, (y += 14));
  doc.text(`${l.generated}: ${ddmmyyyy(date)}`, margin, (y += 14));

  // Palabras: 3 columnas × 8 filas, numeradas en orden de lectura por columna
  y += 20;
  const cols = 3;
  const rows = Math.ceil(words.length / cols);
  const boxH = rows * 30 + 24;
  doc.setDrawColor(0, 92, 187).setLineWidth(1.5).roundedRect(margin, y, width - margin * 2, boxH, 10, 10);
  const colW = (width - margin * 2) / cols;
  words.forEach((word, i) => {
    const col = Math.floor(i / rows);
    const row = i % rows;
    const x = margin + 20 + col * colW;
    const wy = y + 32 + row * 30;
    doc.setFont('courier', 'normal').setFontSize(10).setTextColor(120).text(String(i + 1).padStart(2, ' '), x, wy);
    doc.setFont('helvetica', 'bold').setFontSize(14).setTextColor(20).text(word, x + 24, wy);
  });
  y += boxH + 32;

  doc.setFont('helvetica', 'bold').setFontSize(12).setTextColor(20).text(l.howTitle, margin, y);
  doc.setFont('helvetica', 'normal').setFontSize(10).setTextColor(50);
  y += 6;
  for (const item of l.how) {
    const lines = doc.splitTextToSize(item, width - margin * 2 - 14) as string[];
    doc.text('•', margin, (y += 16));
    lines.forEach((line, i) => doc.text(line, margin + 14, i === 0 ? y : (y += 13)));
  }

  doc.setFontSize(8).setTextColor(120).text(l.footer, margin, doc.internal.pageSize.getHeight() - 28);
  return doc.output('blob');
}
