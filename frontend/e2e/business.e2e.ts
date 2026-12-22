import { expect, test } from '@playwright/test';
import { createAccount, registerViaUi } from './helpers';

test('negocio: activar, cliente, cotización → documento de cobro → cobro con ingreso, y vista imprimible', async ({ page }) => {
  await registerViaUi(page, {
    name: 'Emi Emprendedora',
    email: `e2e-negocio-${Date.now()}@example.com`,
    password: 'contraseña-de-ingreso-1',
    passphrase: 'clave de descifrado de negocio',
  });
  await page.getByRole('link', { name: 'Cuentas' }).click();
  await createAccount(page, { name: 'Banco Negocio', type: 'Cuenta bancaria', initial: '0' });

  // Sin activar, Negocio no aparece en el menú; se llega desde Ajustes
  await expect(page.getByRole('navigation').getByRole('link', { name: 'Negocio' })).toHaveCount(0);
  await page.goto('/ajustes');
  await page.getByTestId('business-open').click();
  await expect(page.getByTestId('business-activate')).toBeVisible();
  await page.getByTestId('business-activate-btn').click();
  let dialog = page.getByRole('dialog');
  await dialog.getByTestId('party-name').fill('Estudio Emi');
  await dialog.getByLabel('RUC / cédula').fill('8-123-456');
  await dialog.getByRole('button', { name: 'Guardar' }).click();
  await expect(dialog).toHaveCount(0);
  await expect(page.getByTestId('tab-documents')).toBeVisible();
  await expect(page.getByRole('navigation').first().getByRole('link', { name: 'Negocio' })).toBeVisible();

  // Cliente
  await page.getByTestId('tab-clients').click();
  await page.getByTestId('new-client').click();
  dialog = page.getByRole('dialog');
  await dialog.getByTestId('party-name').fill('Cliente Uno S.A.');
  await dialog.getByRole('button', { name: 'Guardar' }).click();
  await expect(page.getByText('Cliente Uno S.A.')).toBeVisible();

  // Cotización con ITBMS 7 %: 2 × 150.00 = 300.00 + 21.00 = 321.00
  await page.getByTestId('tab-documents').click();
  await page.getByTestId('new-quote').click();
  dialog = page.getByRole('dialog');
  await dialog.getByTestId('doc-client').click();
  await page.getByRole('option', { name: 'Cliente Uno S.A.' }).click();
  await dialog.getByTestId('item-desc-0').fill('Diseño de logo');
  await dialog.getByLabel('Cantidad').fill('2');
  await dialog.getByTestId('item-price-0').fill('150');
  await expect(dialog.getByTestId('doc-totals')).toContainText('$321.00');
  await dialog.getByTestId('doc-save').click();
  await expect(dialog).toHaveCount(0);
  await expect(page.getByText('Borrador').first()).toBeVisible();

  // Emitir: recibe el número 0001
  await page.locator('[data-testid^="doc-menu-"]').first().click();
  await page.getByTestId('act-issue').click();
  await page.getByRole('alertdialog').getByRole('button', { name: 'Emitir' }).click();
  await expect(page.getByText('Cotización 0001')).toBeVisible();

  // Aceptada → documento de cobro (copia las líneas)
  await page.locator('[data-testid^="doc-menu-"]').first().click();
  await page.getByTestId('act-accept').click();
  await expect(page.getByText('Aceptada')).toBeVisible();
  await page.locator('[data-testid^="doc-menu-"]').first().click();
  await page.getByTestId('act-to-invoice').click();
  dialog = page.getByRole('dialog');
  await expect(dialog.getByTestId('doc-totals')).toContainText('$321.00');
  await dialog.getByTestId('doc-save').click();
  await expect(dialog).toHaveCount(0);

  // Emitir el documento de cobro y cobrarlo registrando el ingreso
  await page.locator('[data-testid^="doc-menu-"]').first().click();
  await page.getByTestId('act-issue').click();
  await page.getByRole('alertdialog').getByRole('button', { name: 'Emitir' }).click();
  await expect(page.getByText('Documento de cobro 0001')).toBeVisible();
  await expect(page.getByTestId('kpi-pending')).toHaveText('$321.00');
  await page.locator('[data-testid^="doc-menu-"]').first().click();
  await page.getByTestId('act-pay').click();
  dialog = page.getByRole('dialog');
  await dialog.getByTestId('pay-account').click();
  await page.getByRole('option', { name: 'Banco Negocio' }).click();
  await dialog.getByTestId('pay-confirm').click();
  await expect(dialog).toHaveCount(0);
  await expect(page.getByTestId('kpi-pending')).toHaveText('—');

  // El ingreso quedó en la cuenta
  await page.getByRole('link', { name: 'Movimientos' }).first().click();
  await expect(page.getByText('Cliente Uno S.A. · 0001')).toBeVisible();

  // Vista imprimible
  await page.goto('/negocio');
  await page.locator('[data-testid^="doc-menu-"]').first().click();
  await page.getByRole('menuitem', { name: 'Ver / imprimir' }).click();
  const sheet = page.getByTestId('doc-sheet');
  await expect(sheet).toContainText('Documento de cobro 0001');
  await expect(sheet).toContainText('Estudio Emi');
  await expect(sheet).toContainText('$321.00');
  await expect(sheet).toContainText('No es una factura fiscal');

  // Plantillas: la de "Mi negocio" por defecto, y se puede cambiar en la vista
  await expect(sheet).toHaveClass(/classic/);
  await page.getByTestId('template-modern').click();
  await expect(sheet).toHaveClass(/modern/);
  await page.getByTestId('palette-red').click();
  await expect(page.getByTestId('doc-sheet').locator('.top')).toHaveCSS('background-color', 'rgb(179, 38, 30)');
});
