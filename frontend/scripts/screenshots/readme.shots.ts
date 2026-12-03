import { resolve } from 'node:path';
import { expect, test, type Page } from '@playwright/test';
import { createAccount, pick, registerViaUi, verifyEmail } from '../../e2e/helpers';

/** Capturas del README con datos ficticios (Panamá). Se guardan en docs/capturas. */
const OUT = resolve(process.cwd(), '../docs/capturas') + '/'; // se corre desde frontend/
const MOBILE = { width: 390, height: 844 };
const DESKTOP = { width: 1440, height: 900 };

const prevMonth = (day: number) => {
  const n = new Date();
  const d = new Date(n.getFullYear(), n.getMonth() - 1, day);
  return `${d.getDate()}/${d.getMonth() + 1}/${d.getFullYear()}`;
};

async function shot(page: Page, name: string, path?: string) {
  if (path) await page.goto(path);
  await page.waitForLoadState('load');
  // Sin avisos emergentes ni cursor parpadeando
  await page.addStyleTag({ content: 'mat-snack-bar-container,.mat-mdc-snack-bar-container{display:none!important}*{caret-color:transparent!important}' });
  await page.waitForTimeout(2000);
  await page.screenshot({ path: `${OUT}${name}.png` });
}

async function tx(page: Page, t: { mode?: 'Gasto' | 'Ingreso'; amount: string; account?: string; desc: string; cat?: string; date?: string }) {
  await page.getByRole('button', { name: 'Nuevo movimiento' }).click();
  const dialog = page.getByRole('dialog');
  if (t.mode) await dialog.getByRole('radio', { name: t.mode }).click();
  await dialog.getByLabel('Monto', { exact: true }).fill(t.amount);
  await pick(page, 'Cuenta', t.account ?? 'Banco General · USD');
  if (t.cat) await pick(page, 'Categoría', t.cat);
  if (t.date) await dialog.getByLabel('Fecha').fill(t.date);
  await dialog.getByLabel('Descripción').fill(t.desc);
  await dialog.getByRole('button', { name: 'Guardar' }).click();
  await expect(dialog).toHaveCount(0);
}

async function debt(page: Page, d: { name: string; amount: string; rate: string; term?: string; minimum?: string }) {
  await page.getByRole('button', { name: 'Nueva deuda' }).click();
  const dialog = page.getByRole('dialog');
  await dialog.getByLabel('Nombre').fill(d.name);
  await dialog.getByLabel('Monto original').fill(d.amount);
  await dialog.getByLabel('Tasa de interés anual').fill(d.rate);
  if (d.term) await dialog.getByLabel('Plazo (meses)').fill(d.term);
  if (d.minimum) await dialog.getByLabel('Cuota o pago mínimo').fill(d.minimum);
  await dialog.getByRole('button', { name: 'Guardar' }).click();
  await expect(dialog).toHaveCount(0);
}

test('capturas del README', async ({ page }) => {
  // Público, sin cuenta
  await page.setViewportSize(DESKTOP);
  await shot(page, 'landing', '/');
  await page.setViewportSize(MOBILE);
  await shot(page, 'herramientas', '/herramientas');

  // Usuaria de demostración con datos ficticios
  const email = `demo-capturas-${Date.now()}@example.com`;
  await registerViaUi(page, { name: 'Ana', email, password: 'contraseña-de-ingreso-1', passphrase: 'clave de descifrado demo' });
  await verifyEmail(page, email);

  await page.goto('/cuentas');
  await createAccount(page, { name: 'Banco General', type: 'Cuenta bancaria', initial: '1,850' });
  await createAccount(page, { name: 'Ahorros', type: 'Cuenta de ahorros', initial: '2,400' });

  await page.goto('/movimientos');
  await tx(page, { mode: 'Ingreso', amount: '1,800', desc: 'Sueldo', date: prevMonth(15) });
  await tx(page, { mode: 'Gasto', amount: '1,150', desc: 'Gastos del mes', date: prevMonth(20) });
  await tx(page, { mode: 'Ingreso', amount: '900', desc: 'Sueldo (quincena)' });
  await tx(page, { mode: 'Gasto', amount: '186.40', cat: 'Supermercado', desc: 'Súper 99' });
  await tx(page, { amount: '42.50', cat: 'Salidas y delivery', desc: 'Cena con amigos' });
  await tx(page, { amount: '35', cat: 'Transporte', desc: 'Metro y taxi' });
  await tx(page, { amount: '28', cat: 'Salidas y delivery', desc: 'Delivery' });

  await page.goto('/presupuesto');
  await page.getByRole('button', { name: 'Armar presupuesto' }).click();
  const dialog = page.getByRole('dialog');
  await dialog.getByLabel('Límite para Supermercado').fill('250');
  await dialog.getByLabel('Límite para Salidas y delivery').fill('90');
  await dialog.getByLabel('Límite para Transporte').fill('80');
  await dialog.getByRole('button', { name: 'Guardar' }).click();
  await expect(dialog).toHaveCount(0);

  await page.goto('/deudas');
  await debt(page, { name: 'Préstamo de auto', amount: '12,000', rate: '8', term: '60' });
  await debt(page, { name: 'Tarjeta Visa', amount: '1,200', rate: '19', minimum: '60' });

  await page.goto('/ahorro');
  await page.getByRole('button', { name: 'Nueva meta' }).click();
  await pick(page, 'Tipo', 'Fondo de emergencia');
  await dialog.getByLabel('Nombre').fill('Fondo de emergencia');
  await dialog.getByLabel('Monto objetivo').fill('3,450');
  await pick(page, 'Cuenta donde está la plata (opcional)', 'Ahorros');
  await dialog.getByRole('button', { name: 'Guardar' }).click();
  await expect(dialog).toHaveCount(0);
  await page.getByRole('button', { name: 'Nueva meta' }).click();
  await dialog.getByLabel('Nombre').fill('Vacaciones en Bocas del Toro');
  await dialog.getByLabel('Monto objetivo').fill('800');
  await dialog.getByRole('button', { name: 'Guardar' }).click();
  await expect(dialog).toHaveCount(0);
  await page.locator('mat-card[data-goal="Vacaciones en Bocas del Toro"]').getByRole('button', { name: 'Aportar' }).click();
  await dialog.getByLabel('Monto (negativo para retirar)').fill('320');
  await dialog.getByRole('button', { name: 'Guardar' }).click();
  await expect(dialog).toHaveCount(0);

  // Celular
  await shot(page, 'movimientos', '/movimientos');
  await shot(page, 'presupuesto', '/presupuesto');
  await shot(page, 'deudas', '/deudas');
  await shot(page, 'ahorro', '/ahorro');
  await shot(page, 'plan-magico', '/plan');
  await shot(page, 'progreso', '/progreso');

  // Escritorio
  await page.setViewportSize(DESKTOP);
  await shot(page, 'inicio-escritorio', '/inicio');

  // Modo oscuro
  await page.emulateMedia({ colorScheme: 'dark' });
  await page.setViewportSize(MOBILE);
  await shot(page, 'presupuesto-oscuro', '/presupuesto');
});
