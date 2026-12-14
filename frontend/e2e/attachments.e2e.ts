import { expect, test } from '@playwright/test';
import { createAccount, pick, registerViaUi } from './helpers';

const PNG = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8DwHwAFBQIAX8jx0gAAAABJRU5ErkJggg==', 'base64');
const PDF = Buffer.from('%PDF-1.4\n%%EOF\n');

test('comprobantes: varios archivos en un salario, se ven tras recargar y se borran', async ({ page }) => {
  await registerViaUi(page, {
    name: 'Ana Sueldo',
    email: `e2e-files-${Date.now()}@example.com`,
    password: 'contraseña-de-ingreso-1',
    passphrase: 'clave de descifrado de comprobantes',
  });
  await page.getByRole('link', { name: 'Cuentas' }).click();
  await createAccount(page, { name: 'Banco', type: 'Cuenta bancaria', initial: '0' });
  await page.getByRole('link', { name: 'Movimientos' }).click();
  await page.getByRole('button', { name: 'Nuevo movimiento' }).click();
  const dialog = page.getByRole('dialog');
  await dialog.getByRole('radio', { name: 'Ingreso' }).or(dialog.getByRole('button', { name: 'Ingreso' })).click();
  await dialog.getByLabel('Monto', { exact: true }).fill('1500');
  await pick(page, 'Cuenta', 'Banco · USD');
  await dialog.getByLabel('Descripción').fill('Quincena');
  await dialog.getByRole('button', { name: 'Guardar' }).click();
  await expect(dialog).toHaveCount(0);

  const row = page.locator('li[data-tx="Quincena"]');
  await row.getByRole('button', { name: /^Acciones de/ }).click();
  await page.getByRole('menuitem', { name: 'Comprobantes' }).click();
  await dialog.getByTestId('attachment-input').setInputFiles([
    { name: 'talonario.pdf', mimeType: 'application/pdf', buffer: PDF },
    { name: 'foto.png', mimeType: 'image/png', buffer: PNG },
    { name: 'falso.pdf', mimeType: 'application/pdf', buffer: Buffer.from('<html></html>') },
  ]);
  await expect(dialog.getByRole('alert')).toContainText('«falso.pdf» no es un PDF');
  await expect(dialog.locator('li')).toHaveCount(2);
  await dialog.getByRole('button', { name: 'Cerrar' }).click();

  // Sigue ahí tras recargar (viene del servidor y se descifra)
  await page.reload();
  await row.getByRole('button', { name: 'Comprobantes de Quincena (2)' }).click();
  await dialog.getByRole('button', { name: 'foto.png', exact: false }).first().click();
  await expect(dialog.getByTestId('attachment-preview').locator('img')).toBeVisible();
  await dialog.getByRole('button', { name: 'talonario.pdf', exact: false }).first().click();
  const download = page.waitForEvent('download');
  await dialog.getByRole('link', { name: 'Descargar' }).click();
  expect((await download).suggestedFilename()).toBe('talonario.pdf');

  await dialog.getByRole('button', { name: 'Eliminar foto.png' }).click();
  await page.getByRole('alertdialog').getByRole('button', { name: 'Eliminar' }).click();
  await expect(dialog.locator('li')).toHaveCount(1);
});
