// Valida los pedidos de Negocio de la app (volcados por test/business_repo_test.dart con CAPTURE_OUT)
// contra los esquemas zod REALES del backend. Uso:
//   CAPTURE_OUT=/tmp/biz.json flutter test test/business_repo_test.dart
//   (cd backend && pnpm install)   &&   npx tsx mobile/tool/validate_business.mjs /tmp/biz.json
import fs from 'node:fs';
import { createClientSchema, updateClientSchema, createDocumentSchema, updateDocumentSchema, documentStatusSchema } from '../../backend/src/business/business.schemas.ts';

const { calls } = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'));
let ok = 0;
let bad = 0;
const check = (name, schema, body) => {
  const r = schema.safeParse(body);
  if (r.success) ok++;
  else {
    bad++;
    console.log('✗', name, JSON.stringify(r.error.issues.slice(0, 3)));
  }
};
for (const c of calls) {
  if (c.method === 'GET' || c.method === 'DELETE') continue;
  const p = c.path;
  if (p.endsWith('/business/clients')) check('POST client', createClientSchema, c.body);
  else if (/\/business\/clients\/[^/]+$/.test(p)) check('PUT client', updateClientSchema, c.body);
  else if (p.endsWith('/business/documents')) check('POST document', createDocumentSchema, c.body);
  else if (/\/documents\/[^/]+\/status$/.test(p)) check('POST status', documentStatusSchema, c.body);
  else if (/\/business\/documents\/[^/]+$/.test(p)) check('PUT document', updateDocumentSchema, c.body);
}
console.log(`${ok} pedidos válidos, ${bad} inválidos`);
process.exit(bad ? 1 : 0);
