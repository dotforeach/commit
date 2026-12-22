import { Injectable, NotFoundException, UnauthorizedException } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import type { Request, Response } from 'express';
import type { Env } from '../config/env.schema.js';
import { AuthService } from '../auth/auth.service.js';
import { PrismaService } from '../prisma/prisma.service.js';
import { isAdminToken } from './admin-auth.js';
import { ADMIN_SESSION_MS, generateTotpSecret, openSecret, otpauthUri, sealSecret, signSession, verifySession, verifyTotp } from './totp.js';

export const ADMIN_COOKIE = 'admin';
const cookieOptions = () => ({ httpOnly: true, secure: process.env.NODE_ENV === 'production', sameSite: 'strict' as const, path: '/api/admin' });

export type LoginResult =
  | { status: 'ok'; email: string }
  | { status: 'code' }
  | { status: 'setup'; secret: string; otpauthUri: string };

/**
 * Acceso al panel de operador. Dos formas de entrar:
 *  - **Sesión**: correo + contraseña de una cuenta con `isOperator` + código TOTP (obligatorio). Cookie HttpOnly firmada, 8 h.
 *  - **Token** (`x-admin-token` = ADMIN_TOKEN): para scripts (push_learn.sh) y para conceder o reiniciar operadores.
 */
@Injectable()
export class AdminAccess {
  constructor(
    private readonly config: ConfigService<Env, true>,
    private readonly prisma: PrismaService,
    private readonly auth: AuthService,
  ) {}

  private get jwtSecret() {
    return this.config.get('JWT_SECRET', { infer: true });
  }

  /** ¿Trae el token de operador o una sesión de operador vigente? */
  async authorize(req: Request): Promise<boolean> {
    if (isAdminToken(this.config, req.headers['x-admin-token'] as string | undefined)) return true;
    return (await this.sessionUser(req)) !== null;
  }

  async sessionUser(req: Request) {
    const id = verifySession(this.jwtSecret, req.cookies?.[ADMIN_COOKIE] as string | undefined);
    if (!id) return null;
    const user = await this.prisma.user.findUnique({ where: { id }, select: { id: true, email: true, isOperator: true, totpEnabledAt: true, deletedAt: true } });
    return user && user.isOperator && user.totpEnabledAt && !user.deletedAt ? user : null;
  }

  /**
   * Paso 1 (sin código): valida la contraseña y dice qué falta: `code` (ya tiene 2FA) o `setup` (primera vez: devuelve el secreto).
   * Paso 2 (con código): confirma el 2FA (si era la primera vez) o lo verifica, y abre la sesión.
   * Cualquier fallo de contraseña, rol o cuenta responde igual, sin revelar cuál fue.
   */
  async login(email: string, password: string, code: string | undefined, res: Response): Promise<LoginResult> {
    const bad = () => new UnauthorizedException('Correo, contraseña o código incorrectos');
    const base = await this.auth.verifyCredentials(email, password);
    if (!base) throw bad();
    const user = await this.prisma.user.findUnique({ where: { id: base.id }, select: { id: true, email: true, isOperator: true, deletedAt: true, totpSecret: true, totpEnabledAt: true, totpLastStep: true } });
    if (!user || !user.isOperator || user.deletedAt) throw bad();

    let secret = user.totpSecret ? openSecret(this.jwtSecret, user.totpSecret) : null;
    if (!user.totpEnabledAt && !secret) {
      secret = generateTotpSecret();
      await this.prisma.user.update({ where: { id: user.id }, data: { totpSecret: sealSecret(this.jwtSecret, secret) } });
    }
    if (!secret) throw bad();
    if (!code) return user.totpEnabledAt ? { status: 'code' } : { status: 'setup', secret, otpauthUri: otpauthUri(secret, user.email) };

    const step = verifyTotp(secret, code);
    if (step === null) throw bad();
    // Un código solo sirve una vez: el UPDATE condicionado también cierra la carrera entre dos intentos simultáneos.
    const claimed = await this.prisma.user.updateMany({
      where: { id: user.id, OR: [{ totpLastStep: null }, { totpLastStep: { lt: step } }] },
      data: { totpLastStep: step, ...(user.totpEnabledAt ? {} : { totpEnabledAt: new Date() }) },
    });
    if (claimed.count === 0) throw bad();
    res.cookie(ADMIN_COOKIE, signSession(this.jwtSecret, user.id), { ...cookieOptions(), maxAge: ADMIN_SESSION_MS });
    return { status: 'ok', email: user.email };
  }

  logout(res: Response) {
    res.clearCookie(ADMIN_COOKIE, cookieOptions());
  }

  /** Solo con ADMIN_TOKEN: concede o quita el rol, y/o reinicia el 2FA (autenticador perdido). */
  async grant(email: string, operator: boolean, resetTotp: boolean) {
    const user = await this.prisma.user.findFirst({ where: { email, deletedAt: null }, select: { id: true } });
    if (!user) throw new NotFoundException('No existe esa cuenta');
    const reset = resetTotp || !operator;
    const updated = await this.prisma.user.update({
      where: { id: user.id },
      data: { isOperator: operator, ...(reset ? { totpSecret: null, totpEnabledAt: null, totpLastStep: null } : {}) },
      select: { email: true, isOperator: true, totpEnabledAt: true },
    });
    return { email: updated.email, isOperator: updated.isOperator, totpEnabled: updated.totpEnabledAt !== null };
  }
}
