import { defineConfig } from '@playwright/test';

/**
 * Capturas para el README (docs/capturas): `pnpm screenshots` con el stack de desarrollo levantado.
 * Crea un usuario de demostración con datos ficticios; no corre con la suite e2e.
 */
export default defineConfig({
  testDir: './scripts/screenshots',
  testMatch: '**/*.shots.ts',
  timeout: 300_000,
  workers: 1,
  use: {
    baseURL: process.env.E2E_BASE_URL ?? 'http://localhost:4200',
    viewport: { width: 390, height: 844 },
    deviceScaleFactor: 2,
    colorScheme: 'light',
    locale: 'es-PA',
    timezoneId: 'America/Panama',
  },
  projects: [{ name: 'chromium', use: { browserName: 'chromium' } }],
});
