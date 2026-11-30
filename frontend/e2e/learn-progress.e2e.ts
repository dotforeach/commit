import { expect, test, type Page } from '@playwright/test';
import { QUIZZES } from '../src/app/features/learn/quizzes';
import { registerViaUi, unlock } from './helpers';

const SLUG = 'fondo-de-emergencia';
const quiz = QUIZZES[SLUG];

/** Responde el quiz eligiendo por texto (las opciones se mezclan). `wrong`: falla la primera. */
async function answer(page: Page, { wrong = false } = {}) {
  for (const [i, q] of quiz.entries()) {
    const pick = wrong && i === 0 ? q.options.find((_, k) => k !== q.answer)! : q.options[q.answer];
    await page.locator(`[data-question="${i}"] label`, { hasText: pick }).click();
  }
  await page.getByTestId('quiz-submit').click();
}

test('visitante: el quiz completa el artículo y la barra avanza (y persiste)', async ({ page }) => {
  await page.goto('/aprende');
  await expect(page.getByTestId('learn-progress-count')).toHaveText('0 de 45 artículos');

  await page.goto(`/aprende/${SLUG}`);
  await answer(page, { wrong: true });
  await expect(page.getByTestId('quiz-failed')).toContainText('Acertaste 2 de 3');
  await page.getByTestId('quiz-retry').click();
  await answer(page);
  await expect(page.getByTestId('quiz-passed')).toBeVisible();

  await page.goto('/aprende');
  await expect(page.getByTestId('learn-progress-count')).toHaveText('1 de 45 artículos');
  await expect(page.locator(`[data-article="${SLUG}"] [data-testid="article-done"]`)).toBeVisible();
  await page.reload();
  await expect(page.getByTestId('learn-progress-count')).toHaveText('1 de 45 artículos');
  await page.goto(`/aprende/${SLUG}`);
  await expect(page.getByTestId('quiz-already-done')).toBeVisible();
});

test('con cuenta: el progreso se guarda sellado y aparece en otro dispositivo', async ({ page, browser }) => {
  const email = `e2e-learn-${Date.now()}@example.com`;
  const password = 'contraseña-de-ingreso-1';
  const passphrase = 'clave de descifrado del aprendizaje';
  await registerViaUi(page, { name: 'Aprende', email, password, passphrase });

  // Navegando dentro de la app (sin recargar): las claves siguen abiertas y el progreso se sincroniza
  await page.getByTestId('nav-learn').click();
  await page.locator(`[data-article="${SLUG}"]`).click();
  // Lo que viaja al servidor va sellado: ni el slug ni el JSON del progreso en claro
  const put = page.waitForRequest((r) => r.url().endsWith('/api/me/learning') && r.method() === 'PUT');
  await answer(page);
  await expect(page.getByTestId('quiz-passed')).toBeVisible();
  const body = (await put).postDataJSON() as { sealed: string };
  const bytes = Buffer.from(body.sealed, 'base64');
  expect(bytes.length).toBeGreaterThan(48);
  expect(bytes.toString('latin1')).not.toContain(SLUG);
  expect(bytes.toString('latin1')).not.toContain('completed');

  // Otro dispositivo (contexto nuevo, sin localStorage): ingresa, desbloquea y ve su progreso
  const other = await browser.newContext();
  const p2 = await other.newPage();
  await p2.goto('/ingresar');
  await p2.getByLabel('Email').fill(email);
  await p2.getByLabel('Contraseña de ingreso').fill(password);
  await p2.getByRole('button', { name: 'Ingresar' }).click();
  await unlock(p2, passphrase);
  await expect(p2).toHaveURL(/\/inicio$/); // desbloqueo terminado (claves guardadas en la pestaña)
  // Recargando directo en Aprende (F5): la pestaña reabre sus claves y sincroniza
  await p2.goto('/aprende');
  await expect(p2.getByTestId('learn-progress-count')).toHaveText('1 de 45 artículos', { timeout: 10_000 });
  await other.close();
});
