import { timingSafeEqual } from 'node:crypto';
import type { ConfigService } from '@nestjs/config';
import type { Env } from '../config/env.schema.js';

/** Token de operador (ADMIN_TOKEN) en tiempo constante. Sin token configurado, nadie entra. */
export function isAdminToken(config: ConfigService<Env, true>, given: string | undefined): boolean {
  const expected = config.get('ADMIN_TOKEN', { infer: true });
  if (!expected || !given) return false;
  const a = Buffer.from(given);
  const b = Buffer.from(expected);
  return a.length === b.length && timingSafeEqual(a, b);
}
