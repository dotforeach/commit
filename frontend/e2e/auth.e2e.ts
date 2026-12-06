import { expect, test } from '@playwright/test';
import { registerViaUi } from './helpers';

const password = 'contraseña-de-ingreso-1';
const passphrase = 'mi clave de descifrado larga';

test('registro → datos cifrados → bloqueo → desbloqueo → recarga → login', async ({ page }) => {
  const email = `e2e-${Date.now()}@example.com`;
  const requests: string[] = [];
  page.on('request', (r) => {
    if (r.url().includes('/api/')) requests.push(r.postData() ?? '');
  });

  const phrase = await registerViaUi(page, { name: 'Ana Prueba', email, password, passphrase });

  // Inicio: el nombre del hogar se descifró en el navegador
  await expect(page.getByText('Hola, Ana Prueba')).toBeVisible();
  await expect(page.getByText('Finanzas de Ana Prueba')).toBeVisible();

  // Nada sensible viajó en claro al servidor
  const sent = requests.join('\n');
  expect(sent).not.toContain(passphrase);
  expect(sent).not.toContain(phrase.join(' '));
  expect(sent).not.toContain('Finanzas de Ana Prueba');
  expect(sent).not.toContain('Supermercado');

  // Bloquear y desbloquear (clave incorrecta primero)
  await page.getByRole('button', { name: 'Bloquear' }).click();
  await expect(page).toHaveURL(/\/desbloquear$/);
  await page.getByLabel('Clave de descifrado').fill('clave equivocada');
  await page.getByRole('button', { name: 'Desbloquear' }).click();
  await expect(page.getByRole('alert')).toHaveText('Clave de descifrado incorrecta.', { timeout: 15_000 });
  await page.getByLabel('Clave de descifrado').fill(passphrase);
  await page.getByRole('button', { name: 'Desbloquear' }).click();
  // Animación de descifrado mientras trabaja (el texto final llega a lectores de pantalla)
  await expect(page.getByTestId('decrypt-text')).toBeVisible();
  await expect(page.getByText('Finanzas de Ana Prueba')).toBeVisible({ timeout: 15_000 });

  // Recargar (F5): la pestaña sigue desbloqueada, sin pedir la clave
  await page.reload();
  await expect(page).toHaveURL(/\/inicio$/);
  await expect(page.getByText('Finanzas de Ana Prueba')).toBeVisible({ timeout: 15_000 });
  // Lo guardado en la pestaña está cifrado (no son las claves en claro)
  const stored = await page.evaluate(() => sessionStorage.getItem('commit.session.keys') ?? '');
  expect(stored).toMatch(/^[A-Za-z0-9+/=]+\.[A-Za-z0-9+/=]+$/);

  // Otra pestaña no hereda el desbloqueo: pide la clave
  const other = await page.context().newPage();
  await other.goto('/inicio');
  await expect(other).toHaveURL(/\/desbloquear$/);
  await other.close();

  // Bloquear borra lo guardado: al recargar pide la clave
  await page.getByRole('button', { name: 'Bloquear' }).click();
  await expect(page).toHaveURL(/\/desbloquear$/);
  await page.reload();
  await expect(page).toHaveURL(/\/desbloquear$/);
  expect(await page.evaluate(() => sessionStorage.getItem('commit.session.keys'))).toBeNull();
  await page.getByLabel('Clave de descifrado').fill(passphrase);
  await page.getByRole('button', { name: 'Desbloquear' }).click();
  await expect(page.getByText('Finanzas de Ana Prueba')).toBeVisible({ timeout: 15_000 });

  // Cerrar sesión y volver a entrar
  await page.getByRole('button', { name: 'Cerrar sesión' }).click();
  await expect(page).toHaveURL(/\/ingresar$/);
  await page.getByLabel('Email').fill(email);
  await page.getByLabel('Contraseña de ingreso').fill('incorrecta-123');
  await page.getByRole('button', { name: 'Ingresar' }).click();
  await expect(page.getByRole('alert')).toHaveText('Email o contraseña incorrectos.');
  await page.getByLabel('Contraseña de ingreso').fill(password);
  await page.getByRole('button', { name: 'Ingresar' }).click();
  await expect(page).toHaveURL(/\/desbloquear$/);
  await page.getByLabel('Clave de descifrado').fill(passphrase);
  await page.getByRole('button', { name: 'Desbloquear' }).click();
  await expect(page.getByText('Finanzas de Ana Prueba')).toBeVisible({ timeout: 15_000 });
});
