// Vectores de importes de Negocio generados con el business-math.ts REAL de la web.
// Uso (desde una carpeta con tsx instalado):  npx tsx business_vectors.mjs <ruta-al-repo> <salida.json>
import fs from 'node:fs';
const [repo, out] = process.argv.slice(2);
const m = await import(`${repo}/frontend/src/app/features/business/business-math.ts`);
const item = (quantity, unitPrice, discountPct = '0', taxPct = '0') => ({ description: 'x', quantity, unitPrice, discountPct, taxPct });
const cases = [
  [item('3', '19.99', '0', '7')],
  [item('1', '200', '10', '7')],
  [item('3', '0.10')],
  [item('1', '1.005')],
  [item('1.5', '33.33')],
  [item('1', '100', '0', '7'), item('1', '50'), item('1', '200', '0', '7')],
  [item('2', '1,250.50', '5', '7'), item('0.333', '99.99', '12.5', '10')],
  [item('7', '13.37', '3.3', '7'), item('12', '4.995', '0', '15'), item('1', 'abc')],
  [],
];
const vectors = cases.map((items) => ({
  items,
  totals: m.documentTotals(items.filter(m.isFilledItem)),
  lines: items.map((i) => { const l = m.lineTotals(i); return { gross: l.gross.toString(), discount: l.discount.toString(), net: l.net.toString(), tax: l.tax.toString(), total: l.total.toString() }; }),
  taxByRate: m.taxByRate(items.filter(m.isFilledItem)),
}));
fs.writeFileSync(out, JSON.stringify(vectors));
console.log(`${vectors.length} casos`);
