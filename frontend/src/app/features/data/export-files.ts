import { PIE_COLORS, type PieSlice } from '../../shared/pie';
import type { PortableBackup } from './backup-codec';
import type { Report } from './report';

export type ExportFormat = 'json' | 'xlsx' | 'pdf';
export const EXPORT_FORMATS: ExportFormat[] = ['json', 'xlsx', 'pdf'];

export interface ExportFile {
  name: string;
  blob: Blob;
}

/** Textos del informe (vienen de i18n). */
export interface ReportLabels {
  title: string;
  generated: string;
  period: string;
  income: string;
  expense: string;
  balance: string;
  byCategory: string;
  noExpenses: string;
  accounts: string;
  transactions: string;
  columns: { date: string; type: string; account: string; category: string; description: string; amount: string; currency: string; name: string };
  summary: string;
  records: string;
  privacy: string;
}

const stamp = (iso: string) => iso.slice(0, 10);

/** Fila plana para Excel: columnas en claro + los campos descifrados (`data.*`). */
function flatten(row: Record<string, unknown>): Record<string, string | number | boolean | null> {
  const out: Record<string, string | number | boolean | null> = {};
  for (const [k, v] of Object.entries(row)) {
    if (k === 'data' && v && typeof v === 'object') {
      for (const [dk, dv] of Object.entries(v as Record<string, unknown>)) out[`data.${dk}`] = dv === null || typeof dv !== 'object' ? (dv as string | number | boolean | null) : JSON.stringify(dv);
    } else out[k] = v === null || typeof v !== 'object' ? (v as string | number | boolean | null) : JSON.stringify(v);
  }
  return out;
}

export function jsonFile(b: PortableBackup): ExportFile {
  return { name: `commit-respaldo-${stamp(b.exportedAt)}.json`, blob: new Blob([JSON.stringify(b, null, 2)], { type: 'application/json' }) };
}

export async function xlsxFile(b: PortableBackup, r: Report, l: ReportLabels): Promise<ExportFile> {
  const { default: writeXlsxFile } = await import('write-excel-file/browser');
  const bold = (value: string) => ({ value, fontWeight: 'bold' as const });
  const c = l.columns;
  const sheets = [
    {
      sheet: l.summary.slice(0, 31),
      data: [
        [bold(l.title)],
        [l.generated, b.exportedAt],
        [l.period, r.from && r.to ? `${r.from} – ${r.to}` : '—'],
        [`${l.income} (${r.baseCurrency})`, r.income],
        [`${l.expense} (${r.baseCurrency})`, r.expense],
        [`${l.balance} (${r.baseCurrency})`, r.income - r.expense],
        [],
        [bold(l.byCategory)],
        ...r.byCategory.map((s) => [s.label, s.value, `${Math.round(s.share * 1000) / 10} %`]),
        [],
        [bold(l.records)],
        ...r.counts.map((x) => [x.table, x.count]),
      ],
    },
    {
      sheet: l.transactions.slice(0, 31),
      data: [
        [c.date, c.type, c.account, c.category, c.description, c.amount, c.currency].map(bold),
        ...r.rows.map((x) => [x.date, x.type, x.account, x.category, x.description, x.amount, x.currency]),
      ],
    },
    {
      sheet: l.accounts.slice(0, 31),
      data: [[c.name, c.type, c.currency].map(bold), ...r.accounts.map((a) => [a.name, a.type, a.currency])],
    },
    // Todas las tablas, con todos sus campos (para quien quiera el detalle completo)
    ...Object.entries(b.tables)
      .filter(([, rows]) => rows.length > 0)
      .map(([table, rows]) => {
        const flat = rows.map(flatten);
        const cols = [...new Set(flat.flatMap((f) => Object.keys(f)))];
        return { sheet: table.slice(0, 31), data: [cols.map(bold), ...flat.map((f) => cols.map((k) => f[k] ?? null))] };
      }),
  ];
  const blob = await writeXlsxFile(sheets).toBlob();
  return { name: `commit-datos-${stamp(b.exportedAt)}.xlsx`, blob };
}

/** Dibuja el pastel en un canvas (para incrustarlo en el PDF). */
function pieImage(slices: PieSlice[], size: number): string {
  const canvas = document.createElement('canvas');
  canvas.width = canvas.height = size;
  const ctx = canvas.getContext('2d')!;
  const cx = size / 2;
  let start = -Math.PI / 2;
  for (const s of slices) {
    const end = start + s.share * Math.PI * 2;
    ctx.beginPath();
    ctx.moveTo(cx, cx);
    ctx.arc(cx, cx, cx - 4, start, end);
    ctx.closePath();
    ctx.fillStyle = s.color === null ? PIE_COLORS.other.light : PIE_COLORS.light[s.color];
    ctx.fill();
    // separación de 2 px entre porciones, del color de la superficie
    ctx.lineWidth = 4;
    ctx.strokeStyle = '#ffffff';
    ctx.stroke();
    start = end;
  }
  return canvas.toDataURL('image/png');
}

const money = (n: number, currency: string) => `${currency} ${n.toLocaleString('en-US', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}`;

export async function pdfFile(b: PortableBackup, r: Report, l: ReportLabels): Promise<ExportFile> {
  const [{ jsPDF }, { autoTable }] = await Promise.all([import('jspdf'), import('jspdf-autotable')]);
  const doc = new jsPDF({ unit: 'pt', format: 'a4' });
  const margin = 40;
  let y = margin;

  doc.setFont('helvetica', 'bold').setFontSize(18).text(l.title, margin, (y += 6));
  doc.setFont('helvetica', 'normal').setFontSize(10).setTextColor(90);
  doc.text(`${l.generated}: ${b.exportedAt.slice(0, 16).replace('T', ' ')} UTC`, margin, (y += 18));
  if (r.from && r.to) doc.text(`${l.period}: ${r.from} – ${r.to}`, margin, (y += 14));
  doc.setTextColor(20);

  // Totales
  y += 14;
  const totals: [string, number][] = [
    [l.income, r.income],
    [l.expense, r.expense],
    [l.balance, r.income - r.expense],
  ];
  totals.forEach(([label, value], i) => {
    const x = margin + i * 170;
    doc.setFontSize(9).setTextColor(90).text(label, x, y + 12);
    doc.setFontSize(14).setTextColor(20).setFont('helvetica', 'bold').text(money(value, r.baseCurrency), x, y + 30);
    doc.setFont('helvetica', 'normal');
  });
  y += 52;

  // Gastos por categoría: pastel + leyenda con monto y porcentaje (la identidad nunca es solo color)
  doc.setFont('helvetica', 'bold').setFontSize(12).text(l.byCategory, margin, (y += 6));
  doc.setFont('helvetica', 'normal');
  y += 10;
  if (r.byCategory.length) {
    const size = 150;
    doc.addImage(pieImage(r.byCategory, 600), 'PNG', margin, y, size, size);
    let ly = y + 14;
    for (const s of r.byCategory) {
      const hex = s.color === null ? PIE_COLORS.other.light : PIE_COLORS.light[s.color];
      doc.setFillColor(hex).rect(margin + size + 24, ly - 8, 10, 10, 'F');
      doc.setFontSize(10).setTextColor(20).text(s.label, margin + size + 42, ly);
      doc.setTextColor(90).text(`${money(s.value, r.baseCurrency)} · ${Math.round(s.share * 1000) / 10} %`, margin + size + 42, ly + 12);
      ly += 26;
    }
    y += size + 20;
  } else {
    doc.setFontSize(10).setTextColor(90).text(l.noExpenses, margin, (y += 12));
    y += 16;
  }
  doc.setTextColor(20);

  const c = l.columns;
  doc.setFont('helvetica', 'bold').setFontSize(12).text(l.accounts, margin, (y += 6));
  autoTable(doc, {
    startY: y + 8,
    head: [[c.name, c.type, c.currency]],
    body: r.accounts.map((a) => [a.name, a.type, a.currency]),
    styles: { fontSize: 9 },
    headStyles: { fillColor: [0, 92, 187] },
    margin: { left: margin, right: margin },
  });
  doc.addPage();
  doc.setFont('helvetica', 'bold').setFontSize(12).text(l.transactions, margin, margin + 6);
  autoTable(doc, {
    startY: margin + 16,
    head: [[c.date, c.account, c.category, c.description, c.amount]],
    body: r.rows.map((x) => [x.date, x.account, x.category, x.description, money(x.type.endsWith('IN') || x.type === 'INCOME' ? x.amount : -x.amount, x.currency)]),
    styles: { fontSize: 8 },
    headStyles: { fillColor: [0, 92, 187] },
    columnStyles: { 4: { halign: 'right' } },
    margin: { left: margin, right: margin },
  });
  // Pie de página en todas las hojas
  const pages = doc.getNumberOfPages();
  for (let p = 1; p <= pages; p++) {
    doc.setPage(p).setFontSize(8).setTextColor(120).text(`${l.privacy} · ${p}/${pages}`, margin, doc.internal.pageSize.getHeight() - 20);
  }
  return { name: `commit-informe-${stamp(b.exportedAt)}.pdf`, blob: doc.output('blob') };
}

/** Un archivo por formato; si hay más de uno, todos juntos en un ZIP. */
export async function buildExport(b: PortableBackup, r: Report, formats: ExportFormat[], l: ReportLabels): Promise<ExportFile> {
  const files: ExportFile[] = [];
  for (const f of EXPORT_FORMATS.filter((x) => formats.includes(x))) {
    files.push(f === 'json' ? jsonFile(b) : f === 'xlsx' ? await xlsxFile(b, r, l) : await pdfFile(b, r, l));
  }
  if (files.length === 1) return files[0];
  const { zipSync } = await import('fflate');
  const entries: Record<string, Uint8Array> = {};
  for (const f of files) entries[f.name] = new Uint8Array(await f.blob.arrayBuffer());
  const zip = zipSync(entries, { level: 6 });
  return { name: `commit-exportacion-${stamp(b.exportedAt)}.zip`, blob: new Blob([zip as BlobPart], { type: 'application/zip' }) };
}
