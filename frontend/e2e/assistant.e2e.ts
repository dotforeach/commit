import { expect, test, type Page } from '@playwright/test';
import { createAccount, registerViaUi, unlock } from './helpers';

/** Espera la pantalla tras recargar; según el dispositivo puede pedir la clave otra vez. */
async function settle(page: Page, passphrase: string, heading: string) {
  const locked = page.getByLabel('Clave de descifrado');
  const ready = page.getByRole('heading', { name: heading, exact: true });
  await expect(locked.or(ready)).toBeVisible({ timeout: 30_000 });
  if (await locked.isVisible()) await unlock(page, passphrase);
}

/** Proveedor de IA simulado: nunca se llama a Anthropic. Devuelve lo que se le pida, en orden. */
async function fakeClaude(page: Page) {
  const requests: string[] = [];
  const reply = (content: unknown[], stop: string) => ({ id: 'msg', type: 'message', role: 'assistant', model: 'claude-opus-5-6', content, stop_reason: stop, usage: { input_tokens: 1200, output_tokens: 34 } });
  await page.route('https://api.anthropic.com/**', async (route) => {
    const headers = { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*' };
    if (route.request().method() === 'OPTIONS') return route.fulfill({ status: 204, headers });
    const body = route.request().postData() ?? '';
    requests.push(body);
    const last = JSON.parse(body).messages.at(-1);
    const wantsMovement = typeof last.content === 'string' && last.content.includes('almuerzo');
    await route.fulfill({
      headers,
      json: wantsMovement
        ? reply([{ type: 'tool_use', id: `u${requests.length}`, name: 'propose_movement', input: { kind: 'expense', amount: 12.5, account: 'Banco', description: 'Almuerzo' } }], 'tool_use')
        : reply([{ type: 'text', text: 'Listo, revisa la tarjeta.' }], 'end_turn'),
    });
  });
  return requests;
}

test('asistente: aviso, registro con confirmación e historial sincronizado', async ({ page }) => {
  test.setTimeout(120_000);
  const requests = await fakeClaude(page);
  const passphrase = 'clave larga para el asistente 42';
  const email = `ia-${Date.now()}@example.com`;
  await registerViaUi(page, { name: 'Prueba IA', email, password: 'contraseña-segura-123', passphrase });

  await page.goto('/cuentas');
  await settle(page, passphrase, 'Cuentas');
  await createAccount(page, { name: 'Banco', initial: '100' });

  await page.getByTestId('nav-assistant').click();
  await page.getByTestId('ai-configure').click();
  await page.getByTestId('ai-agree').click();
  await page.getByTestId('ai-accept').click();
  await page.getByTestId('ai-key').fill('sk-ant-de-prueba');
  await page.getByTestId('ai-save-settings').click();
  await expect(page.getByText('Listo: el asistente está configurado.')).toBeVisible();

  await page.getByRole('radio', { name: 'Chat' }).click();
  await page.getByTestId('ai-input').fill('Registra 12.50 del almuerzo');
  await page.getByTestId('ai-send').click();
  await expect(page.getByTestId('ai-answer')).toContainText('revisa la tarjeta');
  await expect(page.getByTestId('ai-totals')).toContainText('2,400');
  // Nada se guarda hasta confirmar.
  await page.getByTestId('draft-save').click();
  await expect(page.getByTestId('draft-saved')).toBeVisible();
  expect(requests).toHaveLength(2);

  // Recargar borra la memoria: la conversación vuelve desde el historial cifrado.
  await page.reload();
  await settle(page, passphrase, 'Asistente IA');
  await expect(page.getByTestId('ai-answer')).toHaveCount(0);
  await page.getByTestId('ai-tab-history').click();
  await page.getByTestId('ai-conversation').click();
  await expect(page.getByTestId('ai-question')).toContainText('almuerzo');
  await expect(page.getByText('✓ Guardado')).toBeVisible();

  // Al continuar, el modelo recibe lo hablado antes.
  await page.getByTestId('ai-input').fill('Gracias');
  await page.getByTestId('ai-send').click();
  await expect(page.getByTestId('ai-answer')).toHaveCount(2);
  expect(requests.at(-1)).toContain('Registra 12.50 del almuerzo');
  if (process.env.E2E_SHOT) await page.screenshot({ path: process.env.E2E_SHOT, fullPage: true });

  await page.getByTestId('ai-tab-history').click();
  await page.getByRole('button', { name: 'Borrar', exact: true }).click();
  await page.getByRole('alertdialog').getByRole('button', { name: 'Borrar' }).click();
  await expect(page.getByText('Todavía no hay conversaciones guardadas.')).toBeVisible();

  await page.goto('/cuentas');
  await settle(page, passphrase, 'Cuentas');
  await expect(page.locator('li[data-account="Banco"]')).toContainText('87.50');
});
