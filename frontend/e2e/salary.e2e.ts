import { expect, test } from '@playwright/test';
import { registerViaUi } from './helpers';

/** Días del mes que nunca son hoy (así ningún sueldo se registra durante el test). */
const today = new Date().getDate();
const dayA = String((today % 28) + 1);
const dayB = String(((today + 9) % 28) + 1);

test('sueldo quincenal con descuentos de ley (asistente) y cambio a mensual (Recurrentes)', async ({ page }) => {
  await registerViaUi(page, { name: 'Quincena', email: `e2e-salary-${Date.now()}@example.com`, password: 'contraseña-de-ingreso-1', passphrase: 'clave de descifrado del sueldo' });
  await page.getByRole('link', { name: 'Primeros pasos' }).click();
  const step = page.getByRole('region', { name: 'Tu sueldo' });

  // Bruto con descuentos: $1,000 → SS 97.50, SE 12.50, ISR 23.08 → neto $866.92
  await step.getByLabel('Saldo actual').fill('0');
  await step.getByTestId('salary-gross').click();
  await step.getByLabel('Sueldo bruto mensual').fill('1,000');
  await expect(step.getByTestId('salary-net')).toHaveText('$866.92');

  // Quincenal con días a elección
  await step.getByTestId('salary-biweekly').click();
  await step.getByTestId('salary-preset').selectOption('custom');
  await step.getByTestId('salary-day-1').fill(dayA);
  await step.getByTestId('salary-day-2').fill(dayB);
  await expect(step.getByTestId('salary-summary')).toContainText('$433.46');
  await step.getByRole('button', { name: 'Guardar y seguir' }).click();
  await expect(page.getByRole('region', { name: 'Gastos fijos' })).toBeVisible();

  // En Recurrentes quedan las dos quincenas, cada una con su mitad del neto
  await page.getByRole('link', { name: 'Recurrentes' }).click();
  await expect(page.getByText('Sueldo (1.ª quincena)')).toBeVisible();
  await expect(page.getByText('Sueldo (2.ª quincena)')).toBeVisible();
  await expect(page.getByText('+$433.46')).toHaveCount(2);

  // Configurar sueldo: viene precargado (neto y quincenal) y se cambia a mensual
  await page.getByTestId('configure-salary').click();
  const dialog = page.getByRole('dialog');
  await expect(dialog.getByTestId('salary-amount')).toHaveValue('866.92');
  await expect(dialog.getByTestId('salary-day-1')).toHaveValue(String(Math.min(+dayA, +dayB)));
  await dialog.getByTestId('salary-monthly').click();
  await dialog.getByTestId('salary-day').fill(dayA);
  await expect(dialog.getByTestId('salary-summary')).toContainText(`Cobras $866.92 el día ${dayA}`);
  await dialog.getByTestId('salary-save').click();

  await expect(page.getByText('Sueldo (1.ª quincena)')).toHaveCount(0);
  await expect(page.getByText('+$866.92')).toHaveCount(1);
});

test('hogar en otra moneda: no se ofrecen los descuentos de Panamá', async ({ page }) => {
  await registerViaUi(page, { name: 'Pesos', email: `e2e-salary-ars-${Date.now()}@example.com`, password: 'contraseña-de-ingreso-1', passphrase: 'clave de descifrado en pesos', currency: 'ARS' });
  await page.getByRole('link', { name: 'Primeros pasos' }).click();
  const step = page.getByRole('region', { name: 'Tu sueldo' });
  await expect(step.getByLabel('Sueldo neto mensual')).toBeVisible();
  await expect(step.getByTestId('salary-gross')).toHaveCount(0);
});
