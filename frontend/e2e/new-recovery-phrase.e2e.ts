import { readFileSync } from 'node:fs';
import { expect, test } from '@playwright/test';
import { readPhrase, registerViaUi } from './helpers';

const password = 'contraseña-de-ingreso-1';
const passphrase = 'clave de descifrado de la frase';

test('nueva frase desde Ajustes, con hoja PDF: la anterior deja de servir', async ({ page }) => {
  const email = `e2e-newphrase-${Date.now()}@example.com`;
  const oldPhrase = await registerViaUi(page, { name: 'Fran Frase', email, password, passphrase });
  const household = page.getByText('Finanzas de Fran Frase');

  // Ajustes → Nueva frase: primero con la clave equivocada
  await page.goto('/ajustes');
  await page.getByTestId('new-recovery-phrase').click();
  await expect(page).toHaveURL(/\/ajustes\/frase$/);
  await page.getByLabel('Clave de descifrado').fill('no es esta clave');
  await page.getByRole('button', { name: 'Continuar' }).click();
  await expect(page.getByRole('alert')).toHaveText('Clave de descifrado incorrecta.', { timeout: 15_000 });
  await page.getByLabel('Clave de descifrado').fill(passphrase);
  await page.getByRole('button', { name: 'Continuar' }).click();

  const newPhrase = await readPhrase(page);
  expect(newPhrase).not.toEqual(oldPhrase);

  // La hoja para imprimir se genera en el navegador
  const download = page.waitForEvent('download');
  await page.getByTestId('phrase-pdf').click();
  const pdf = await download;
  expect(pdf.suggestedFilename()).toBe('commit-frase-de-recuperacion.pdf');
  expect(readFileSync((await pdf.path())!).subarray(0, 5).toString()).toBe('%PDF-');

  await page.getByText('Guardé mi frase nueva en un lugar seguro').click();
  await page.getByRole('button', { name: 'Siguiente' }).click();
  const fields = page.getByLabel(/Palabra n\.º \d+/);
  await expect(fields).toHaveCount(3);
  for (let i = 0; i < 3; i++) {
    const field = fields.nth(i);
    const label = await field.evaluate((el) => (el as HTMLInputElement).labels?.[0]?.textContent ?? '');
    await field.fill(newPhrase[Number(/\d+/.exec(label)![0]) - 1]);
  }
  await page.getByRole('button', { name: 'Activar frase nueva' }).click();
  await expect(page.getByTestId('recovery-done')).toBeVisible({ timeout: 15_000 });

  // Aviso por correo, sin la frase (Mailpit puede tardar en indexarlo: se reintenta)
  const search = `http://localhost:8025/api/v1/search?query=${encodeURIComponent(`to:"${email}"`)}`;
  let id = '';
  await expect
    .poll(
      async () => {
        const { messages } = (await (await page.request.get(search)).json()) as { messages: { ID: string; Subject: string }[] };
        id = messages.find((m) => m.Subject === 'Tu frase de recuperación cambió')?.ID ?? '';
        return id;
      },
      { timeout: 15_000 },
    )
    .not.toBe('');
  const body = (await (await page.request.get(`http://localhost:8025/api/v1/message/${id}`)).json()) as { Text: string };
  // Palabras completas ("gen" está dentro de "generó"). El texto del aviso puede compartir alguna
  // con la lista de la frase por casualidad; una filtración traería casi todas.
  const words = new Set(body.Text.normalize('NFC').toLowerCase().split(/[^\p{L}]+/u));
  const leaked = newPhrase.filter((w) => words.has(w.normalize('NFC').toLowerCase()));
  expect(leaked.length, `palabras de la frase en el correo: ${leaked.join(', ')}`).toBeLessThan(newPhrase.length / 3);

  // Bloquear: la frase vieja ya no abre los datos, la nueva sí
  await page.getByRole('link', { name: 'Volver a Ajustes' }).click();
  await page.getByRole('button', { name: 'Bloquear' }).click();
  await page.getByRole('link', { name: '¿Olvidaste tu clave de descifrado?' }).click();
  await page.getByLabel('Frase de recuperación').fill(oldPhrase.join(' '));
  await page.getByRole('button', { name: 'Verificar frase' }).click();
  await expect(page.getByRole('alert')).toHaveText('Esa frase no corresponde a esta cuenta.', { timeout: 15_000 });
  await page.getByLabel('Frase de recuperación').fill(newPhrase.join(' '));
  await page.getByRole('button', { name: 'Verificar frase' }).click();
  await page.getByLabel('Nueva clave de descifrado').fill('clave nueva tras la frase nueva');
  await page.getByLabel('Repite la nueva clave').fill('clave nueva tras la frase nueva');
  await page.getByRole('button', { name: 'Guardar y desbloquear' }).click();
  await expect(page).toHaveURL(/\/inicio$/, { timeout: 30_000 });
  await expect(household).toBeVisible();
});
