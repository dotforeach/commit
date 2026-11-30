import { expect, test, type Page } from '@playwright/test';
import { registerViaUi } from './helpers';

/** Simula el aviso de instalación de Chrome; prompt() queda registrado y la persona acepta. */
async function fakeInstallPrompt(page: Page) {
  await page.addInitScript(() => {
    window.addEventListener('DOMContentLoaded', () => {
      const e = new Event('beforeinstallprompt', { cancelable: true }) as Event & Record<string, unknown>;
      e['prompt'] = () => {
        (window as unknown as { __prompted: boolean }).__prompted = true;
        return Promise.resolve();
      };
      e['userChoice'] = Promise.resolve({ outcome: 'accepted' });
      window.dispatchEvent(e);
    });
  });
}

test('Chrome/Android: el botón abre la ventana de instalación y desaparece al instalar', async ({ page }) => {
  await fakeInstallPrompt(page);
  await page.goto('/');
  const button = page.getByTestId('install-button');
  await expect(button).toBeVisible();
  await button.click();
  expect(await page.evaluate(() => (window as unknown as { __prompted?: boolean }).__prompted)).toBe(true);
  await expect(button).toHaveCount(0);
});

test.describe('iPhone', () => {
  test.use({ userAgent: 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1', viewport: { width: 390, height: 844 } });
  test('muestra los pasos para agregar a inicio', async ({ page }) => {
    await page.goto('/');
    await page.getByTestId('install-button').click();
    await expect(page.getByTestId('install-ios-steps')).toContainText('Agregar a inicio');
  });
});

test('sin soporte de instalación no se ofrece el botón', async ({ page }) => {
  await page.goto('/');
  await expect(page.getByTestId('landing-title')).toBeVisible();
  await expect(page.getByTestId('install-button')).toHaveCount(0);
});

test('Inicio: tarjeta para instalar que se descarta y no vuelve; Ajustes la ofrece siempre', async ({ page }) => {
  await fakeInstallPrompt(page);
  await registerViaUi(page, { name: 'Instala', email: `e2e-install-${Date.now()}@example.com`, password: 'contraseña-de-ingreso-1', passphrase: 'clave de descifrado de instalar' });
  const card = page.getByTestId('install-card');
  await expect(card).toBeVisible();
  await page.getByTestId('install-dismiss').click();
  await expect(card).toHaveCount(0);
  await page.reload();
  await expect(page.getByTestId('home-plan')).toBeVisible();
  await expect(card).toHaveCount(0);
  await page.getByRole('link', { name: 'Ajustes' }).click();
  await expect(page.getByTestId('settings-install').getByTestId('install-button')).toBeVisible();
});

test('manifest: instalable, con atajos y capturas que existen', async ({ request }) => {
  const m = await (await request.get('/manifest.webmanifest')).json();
  expect(m).toMatchObject({ id: '/', display: 'standalone', lang: 'es-PA' });
  expect(m.shortcuts.map((s: { url: string }) => s.url)).toEqual(['/movimientos', '/plan', '/herramientas/impuestos']);
  expect(m.screenshots.filter((s: { form_factor: string }) => s.form_factor === 'narrow').length).toBeGreaterThanOrEqual(1);
  for (const s of m.screenshots) expect((await request.get('/' + s.src)).status(), s.src).toBe(200);
  expect((await request.get('/install-init.js')).status()).toBe(200);
});
