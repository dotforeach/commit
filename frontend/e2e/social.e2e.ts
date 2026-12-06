import { expect, test } from '@playwright/test';
import { registerViaUi } from './helpers';

test('usuarios: sugerencias al invitar por @usuario, aceptar en la app y mensajes cifrados en vivo', async ({ browser }) => {
  test.setTimeout(150_000);
  const stamp = Date.now().toString(36);
  const ownerUser = `lu_${stamp}`;
  const guestUser = `max_${stamp}`;
  const ctxA = await browser.newContext();
  const ctxB = await browser.newContext();
  const a = await ctxA.newPage();
  const b = await ctxB.newPage();

  // Dueña elige su @usuario al registrarse; el invitado lo elige después en Ajustes
  await registerViaUi(a, { name: 'Lu Dueña', email: `e2e-lu-${stamp}@example.com`, password: 'contraseña-de-ingreso-1', passphrase: 'clave de descifrado de Lu', username: ownerUser });
  await registerViaUi(b, { name: 'Max Invitado', email: `e2e-max-${stamp}@example.com`, password: 'contraseña-de-ingreso-2', passphrase: 'clave de descifrado de Max' });
  await b.getByRole('link', { name: 'Ajustes' }).click();
  const card = b.getByTestId('profile-card');
  await card.getByTestId('profile-username').fill(ownerUser);
  await expect(card).toContainText('ya está en uso'); // disponibilidad en vivo
  await card.getByTestId('profile-username').fill(guestUser);
  await expect(card.getByTestId('profile-save')).toBeEnabled();
  await card.getByTestId('profile-save').click();
  await expect(b.getByText(`Listo: ahora eres @${guestUser}.`)).toBeVisible();

  // Dueña: escribe parte del @usuario, elige la sugerencia e invita (sin link)
  await a.goto('/hogar');
  await a.getByTestId('invite-who').fill(guestUser.slice(0, -1)); // casi todo: en una base con corridas viejas hay muchos max_mx…
  const suggestion = a.locator(`mat-option[data-suggestion="${guestUser}"]`);
  await expect(suggestion).toContainText('Max Invitado');
  await suggestion.click();
  await expect(a.getByTestId('invite-who')).toHaveValue(`@${guestUser}`);
  await a.getByRole('button', { name: 'Invitar' }).click();
  await expect(a.getByText(`@${guestUser} verá tu invitación`)).toBeVisible();
  await expect(a.getByTestId('invite-link')).toHaveCount(0);

  // Invitado: la ve en Mi hogar y la acepta desde la app
  await b.goto('/hogar');
  const mine = b.getByTestId('my-invitations');
  await expect(mine).toContainText('Lu Dueña te invitó a su hogar');
  await expect(mine).toContainText(`@${ownerUser}`);
  await mine.getByRole('button', { name: 'Aceptar' }).click();
  await expect(b.getByText('Te sumaste al hogar')).toBeVisible();

  // Dueña: le da acceso (verificando la huella)
  await a.reload();
  const pending = a.locator('li', { hasText: 'Max Invitado' }).filter({ hasText: 'esperando acceso' });
  await pending.getByRole('button', { name: 'Dar acceso' }).click();
  await a.getByRole('alertdialog').getByRole('button', { name: 'Coincide, dar acceso' }).click();
  await expect(a.getByText('Acceso otorgado')).toBeVisible();

  // Invitado: pasa al hogar compartido
  await b.goto('/hogar');
  await b.locator('li[data-household="Finanzas de Lu Dueña"]').getByRole('button', { name: 'Usar este hogar' }).click();
  await expect(b.getByText('Cambiaste de hogar')).toBeVisible();

  // Chat del hogar: la dueña escribe con el chat abierto del otro lado y llega en vivo
  await b.goto('/mensajes/household');
  await expect(b.getByTestId('messages-list')).toContainText('Todavía no hay mensajes');
  await a.goto('/mensajes/household');
  await a.getByTestId('message-input').fill('Hola familia: pagué la luz');
  await a.getByTestId('message-input').press('Enter');
  await expect(a.locator('.bubble.mine')).toContainText('Hola familia: pagué la luz');
  await expect(b.locator('[data-message="Hola familia: pagué la luz"]')).toBeVisible({ timeout: 20_000 });
  await expect(b.locator('[data-message="Hola familia: pagué la luz"]')).toContainText('Lu Dueña');

  // Privado: el invitado escribe a la dueña desde fuera de su conversación → le aparece como no leído
  await a.goto('/inicio');
  await b.goto('/mensajes');
  await b.locator('a[data-conversation="Lu Dueña"]').click();
  // Las dos cuentas son poscuánticas: el primer mensaje crea la clave de la conversación (X-Wing)
  const directKey = b.waitForResponse((r) => r.url().includes('/messages/direct-keys/') && r.request().method() === 'POST');
  const sent = b.waitForRequest((r) => r.url().endsWith('/messages') && r.method() === 'POST');
  await b.getByTestId('message-input').fill('Esto es solo para ti');
  await b.getByTestId('message-send').click();
  expect((await directKey).status()).toBe(204);
  expect((await sent).postDataJSON()).toMatchObject({ kind: 'DIRECT', keyVersion: 1 });
  await expect(b.locator('.bubble.mine')).toContainText('Esto es solo para ti');
  await expect(a.getByTestId('nav-messages')).toHaveAttribute('aria-label', /1 sin leer/, { timeout: 20_000 });
  await a.getByTestId('nav-messages').click();
  await expect(a.locator('a[data-conversation="Max Invitado"] .count')).toHaveText('1');
  await a.locator('a[data-conversation="Max Invitado"]').click();
  await expect(a.locator('[data-message="Esto es solo para ti"]')).toBeVisible();
  await expect(a.getByTestId('nav-messages')).toHaveAttribute('aria-label', /0 sin leer/);

  await ctxA.close();
  await ctxB.close();
});
