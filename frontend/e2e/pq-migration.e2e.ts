import { expect, test } from '@playwright/test';
import { unlock } from './helpers';
import { createLegacyAccount } from './legacy-account';

test('cuenta existente: migra a cifrado poscuántico al desbloquear y se completa con la frase', async ({ page }) => {
  const email = `e2e-pq-${Date.now()}@example.com`;
  const password = 'contraseña-de-ingreso-pq';
  const passphrase = 'clave de descifrado anterior al pq';
  const { phrase } = await createLegacyAccount(page.request, { name: 'Lía Legado', email, password, passphrase });

  // El registro por la API dejó la sesión iniciada. Al desbloquear se publica la clave X-Wing y se
  // vuelven a envolver sus claves de hogar.
  await page.goto('/inicio');
  await unlock(page, passphrase);
  await expect(page.getByText('Finanzas de Lía Legado')).toBeVisible({ timeout: 30_000 });

  // Falta un paso: el aviso pide la frase una vez
  const banner = page.getByTestId('pq-banner');
  await expect(banner).toBeVisible();
  await banner.getByRole('link', { name: 'Activar' }).click();
  await expect(page).toHaveURL(/\/ajustes\/poscuantico$/);

  // Una frase de otra cuenta no sirve
  const card = page.getByTestId('pq-activate');
  const other = [...phrase.slice(12), ...phrase.slice(0, 12)];
  await card.getByTestId('pq-phrase').fill(other.join(' '));
  await card.getByTestId('pq-submit').click();
  await expect(card.getByRole('alert')).toBeVisible();

  // Al completar, su hogar rota a una clave que nunca estuvo envuelta solo con X25519
  const rotation = page.waitForResponse((r) => r.url().includes('/keys/rotate') && r.request().method() === 'POST');
  await card.getByTestId('pq-phrase').fill(phrase.join(' '));
  await card.getByTestId('pq-submit').click();
  expect((await rotation).status()).toBe(201);
  await expect(card.getByTestId('pq-active')).toBeVisible({ timeout: 15_000 });

  // Ajustes muestra la protección activa y el aviso desaparece
  await page.goto('/ajustes');
  await expect(page.getByTestId('pq-status')).toContainText('Activa');
  await page.goto('/inicio');
  await expect(page.getByText('Finanzas de Lía Legado')).toBeVisible();
  await expect(page.getByTestId('pq-banner')).toHaveCount(0);

  // Bloquear y desbloquear: ahora el hogar se abre solo con el envoltorio poscuántico
  await page.getByRole('button', { name: 'Bloquear' }).click();
  await unlock(page, passphrase);
  await expect(page.getByText('Finanzas de Lía Legado')).toBeVisible({ timeout: 30_000 });

  // Y la frase sigue sirviendo para recuperar el acceso
  await page.getByRole('button', { name: 'Bloquear' }).click();
  await page.getByRole('link', { name: '¿Olvidaste tu clave de descifrado?' }).click();
  await page.getByLabel('Frase de recuperación').fill(phrase.join(' '));
  await page.getByRole('button', { name: 'Verificar frase' }).click();
  await page.getByLabel('Nueva clave de descifrado').fill('clave nueva después del pq');
  await page.getByLabel('Repite la nueva clave').fill('clave nueva después del pq');
  await page.getByRole('button', { name: 'Guardar y desbloquear' }).click();
  await expect(page).toHaveURL(/\/inicio$/, { timeout: 30_000 });
  await expect(page.getByText('Finanzas de Lía Legado')).toBeVisible();
});
