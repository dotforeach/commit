import { expect, test, type Page } from '@playwright/test';
import { registerViaUi, unlock } from './helpers';

const PASSPHRASE = 'clave de descifrado dormida';

async function lockedSession(page: Page, id: string) {
  await registerViaUi(page, { name: 'Dor Mido', email: `e2e-unlock-${id}-${Date.now()}@example.com`, password: 'contraseña-de-ingreso-1', passphrase: PASSPHRASE });
  await page.getByRole('button', { name: 'Bloquear' }).click();
  await expect(page).toHaveURL(/\/desbloquear$/);
}

test('desbloqueo con el servidor dormido: avisa que está despertando y después entra', async ({ page }) => {
  await lockedSession(page, 'wake');
  let asleep = true;
  await page.route('**/api/me', (route) => (asleep ? route.fulfill({ status: 503 }) : route.continue()));
  await unlock(page, PASSPHRASE);
  await expect(page.getByTestId('unlock-waking')).toContainText('Despertando el servidor');
  await expect(page.getByRole('alert')).toHaveCount(0);
  asleep = false;
  await expect(page).toHaveURL(/\/inicio$/, { timeout: 30_000 });
});

test('desbloqueo sin poder contactar al servidor: no afirma que la clave esté mal', async ({ page }) => {
  await lockedSession(page, 'down');
  await page.route('**/api/me', (route) => route.fulfill({ status: 500 }));
  await unlock(page, 'otra clave cualquiera');
  await expect(page.getByRole('alert')).toContainText('No pudimos conectar con el servidor');
  await page.unroute('**/api/me');
  await unlock(page, 'otra clave cualquiera');
  await expect(page.getByRole('alert')).toContainText('Clave de descifrado incorrecta');
});
