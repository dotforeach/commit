import { z } from 'zod';

/** 3-20 caracteres: minúsculas, números, guion bajo y punto (sin distinguir mayúsculas). */
export const USERNAME_RE = /^[a-z0-9_.]{3,20}$/;

/** Nombres que podrían confundirse con la app o el soporte. */
const RESERVED = new Set([
  'admin', 'administrador', 'root', 'soporte', 'support', 'ayuda', 'help', 'commit', 'commitapp', 'oficial', 'official',
  'sistema', 'system', 'api', 'estado', 'status', 'null', 'undefined', 'me', 'yo', 'hogar', 'seguridad', 'security', 'staff',
]);

export const usernameSchema = z
  .string()
  .trim()
  .toLowerCase()
  .transform((v) => v.replace(/^@/, ''))
  .pipe(z.string().regex(USERNAME_RE, 'Usa de 3 a 20 caracteres: letras minúsculas, números, _ o .'))
  .refine((v) => !RESERVED.has(v), 'Ese nombre de usuario no está disponible')
  .refine((v) => !/^[._]|[._]$|\.\./.test(v), 'No puede empezar ni terminar con . o _, ni tener .. seguidos');

export const isUniqueUsernameViolation = (error: unknown) =>
  typeof error === 'object' && error !== null && (error as { code?: string }).code === 'P2002' && JSON.stringify((error as { meta?: unknown }).meta ?? '').includes('username');
