import { readFileSync } from 'node:fs';
import { expect, test, type Page } from '@playwright/test';
import { unzipSync } from 'fflate';
import { createAccount, pick, registerViaUi } from './helpers';

async function user(page: Page, name: string) {
  const stamp = Date.now() + Math.floor(Math.random() * 1000);
  await registerViaUi(page, { name, email: `e2e-data-${stamp}@example.com`, password: 'contraseña-de-ingreso-1', passphrase: `clave de descifrado ${name}` });
}

async function exportAs(page: Page, formats: ('json' | 'xlsx' | 'pdf')[]) {
  await page.getByRole('link', { name: 'Ajustes' }).click();
  const card = page.getByTestId('data-card');
  await expect(card.getByTestId('data-json-notice')).toContainText('Solo el formato JSON se puede volver a importar');
  // Dejar ninguno marcado (sea cual sea el estado anterior) y marcar los pedidos
  for (const f of ['json', 'xlsx', 'pdf'] as const) {
    if (await card.getByTestId(`format-${f}`).locator('input').isChecked()) await card.getByTestId(`format-${f}`).click();
  }
  for (const f of formats) await card.getByTestId(`format-${f}`).click();
  const download = page.waitForEvent('download');
  await card.getByTestId('data-export').click();
  const d = await download;
  return { name: d.suggestedFilename(), bytes: readFileSync((await d.path())!) };
}

test('exportar (JSON, PDF, Excel o ZIP) e importar en otro hogar sin duplicar', async ({ page, browser }) => {
  // Persona A: una cuenta y un gasto de este mes
  await user(page, 'Ana');
  await page.getByRole('link', { name: 'Cuentas' }).click();
  await createAccount(page, { name: 'Banco de Ana', type: 'Cuenta bancaria', initial: '500' });
  await page.getByRole('link', { name: 'Movimientos' }).click();
  const dialog = page.getByRole('dialog');
  await page.getByRole('button', { name: 'Nuevo movimiento' }).click();
  await dialog.getByLabel('Monto', { exact: true }).fill('42.50');
  await pick(page, 'Cuenta', 'Banco de Ana · USD');
  await pick(page, 'Categoría', 'Supermercado');
  await dialog.getByLabel('Descripción').fill('Compra del súper');
  await dialog.getByRole('button', { name: 'Guardar' }).click();
  await expect(dialog).toHaveCount(0);

  // Inicio: pastel de gastos del mes por categoría
  await page.getByRole('link', { name: 'Inicio' }).click();
  await expect(page.getByTestId('home-spending')).toContainText('Supermercado');

  // Solo JSON: el respaldo trae los datos DESCIFRADOS
  const json = await exportAs(page, ['json']);
  expect(json.name).toMatch(/^commit-respaldo-\d{4}-\d{2}-\d{2}\.json$/);
  const backup = JSON.parse(json.bytes.toString('utf8'));
  expect(backup).toMatchObject({ format: 'commit-backup', version: 1 });
  expect(backup.tables.accounts.map((a: { data: { name: string } }) => a.data.name)).toContain('Banco de Ana');
  expect(backup.tables.transactions[0].data).toMatchObject({ amount: '42.5', description: 'Compra del súper' });
  expect(JSON.stringify(backup)).not.toContain('"payload"');

  // Sin JSON se avisa que no se podrá volver a importar (quedó JSON marcado: se cambia por PDF)
  await page.getByTestId('format-pdf').click();
  await page.getByTestId('format-json').click();
  await expect(page.getByTestId('data-no-json')).toBeVisible();

  // Solo PDF
  const pdf = await exportAs(page, ['pdf']);
  expect(pdf.name).toMatch(/\.pdf$/);
  expect(pdf.bytes.subarray(0, 5).toString()).toBe('%PDF-');

  // Los tres: un ZIP con los tres archivos
  const zip = await exportAs(page, ['json', 'xlsx', 'pdf']);
  expect(zip.name).toMatch(/^commit-exportacion-.*\.zip$/);
  const entries = Object.keys(unzipSync(new Uint8Array(zip.bytes)));
  expect(entries.some((e) => e.endsWith('.json'))).toBe(true);
  expect(entries.some((e) => e.endsWith('.xlsx'))).toBe(true);
  expect(entries.some((e) => e.endsWith('.pdf'))).toBe(true);

  // Persona B (otro hogar, otro navegador): importa el JSON de A
  const ctx = await browser.newContext();
  const p2 = await ctx.newPage();
  await user(p2, 'Beto');
  await p2.getByRole('link', { name: 'Ajustes' }).click();
  const card = p2.getByTestId('data-card');

  // Un archivo que no es JSON no se acepta
  await card.getByTestId('data-import-file').setInputFiles({ name: 'datos.pdf', mimeType: 'application/pdf', buffer: pdf.bytes });
  await expect(card.getByTestId('data-import-error')).toContainText('Solo se pueden importar archivos JSON');

  await card.getByTestId('data-import-file').setInputFiles({ name: json.name, mimeType: 'application/json', buffer: json.bytes });
  await expect(card.getByTestId('data-import-summary')).toBeVisible();
  await expect(card).toContainText('Cuentas: 1');
  await card.getByTestId('data-import').click();
  await expect(card.getByTestId('data-import-result')).toContainText('importados');
  const first = await card.getByTestId('data-import-result').innerText();
  expect(Number(first.match(/(\d+) registros importados/)![1])).toBeGreaterThan(0);

  // Importar de nuevo el mismo archivo: no duplica nada
  await card.getByTestId('data-import-file').setInputFiles({ name: json.name, mimeType: 'application/json', buffer: json.bytes });
  await card.getByTestId('data-import').click();
  await expect(card.getByTestId('data-import-result')).toContainText('Listo: 0 registros importados');

  // Los datos de A aparecen en el hogar de B
  await card.getByRole('button', { name: 'Ver los datos importados' }).click();
  await p2.getByRole('link', { name: 'Cuentas' }).click();
  await expect(p2.getByText('Banco de Ana')).toBeVisible({ timeout: 15_000 });
  await p2.getByRole('link', { name: 'Movimientos' }).click();
  await expect(p2.getByText('Compra del súper')).toBeVisible();
  await ctx.close();
});

test('/estado: gráfica de registros por tipo de dato', async ({ page }) => {
  await page.goto('/estado');
  await expect(page.getByTestId('status-records')).toBeVisible({ timeout: 15_000 });
  await expect(page.getByTestId('status-records').locator('li').first()).toBeVisible();
});
