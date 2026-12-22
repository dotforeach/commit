import type { INestApplication } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import request from 'supertest';
import type { App } from 'supertest/types.js';
import { PrismaService } from '../src/prisma/prisma.service.js';
import { totpCode, totpStep } from '../src/admin/totp.js';
import { buildRegistration, createTestApp } from './helpers.js';

describe('Panel de operador con usuario, contraseña y TOTP (e2e)', () => {
  let app: INestApplication<App>;
  let prisma: PrismaService;
  const createdUsers: string[] = [];
  const token = 'y'.repeat(30);
  const config = () => app.get(ConfigService) as unknown as { get: (k: string) => unknown };
  let original: (k: string) => unknown;

  beforeEach(async () => {
    app = (await createTestApp()) as INestApplication<App>;
    prisma = app.get(PrismaService);
    const c = config();
    original = c.get.bind(c);
    c.get = (k: string) => (k === 'ADMIN_TOKEN' ? token : original(k));
  });

  afterEach(async () => {
    config().get = original;
    await prisma.household.deleteMany({ where: { members: { some: { userId: { in: createdUsers } } } } });
    await prisma.user.deleteMany({ where: { id: { in: createdUsers } } });
    await app.close();
  });

  const cookieOf = (res: request.Response) => (res.headers['set-cookie'] as unknown as string[] | undefined)?.find((c) => c.startsWith('admin='))?.split(';')[0];

  it('registro → rol → 2FA obligatorio → sesión → un código sirve una sola vez → revocar', async () => {
    const reg = buildRegistration();
    createdUsers.push(reg.userId);
    const server = app.getHttpServer();
    await request(server).post('/api/auth/register').send(reg).expect(201);
    const creds = { email: reg.email, password: reg.password };

    // Sin rol de operador: mismo error que una contraseña mala
    await request(server).post('/api/admin/login').send(creds).expect(401);
    await request(server).post('/api/admin/login').send({ ...creds, password: 'otra-contraseña-larga' }).expect(401);

    // Conceder el rol exige ADMIN_TOKEN
    await request(server).post('/api/admin/operators').send({ email: reg.email }).expect(404);
    const granted = await request(server).post('/api/admin/operators').set('x-admin-token', token).send({ email: reg.email }).expect(200);
    expect(granted.body).toEqual({ email: reg.email, isOperator: true, totpEnabled: false });

    // Primera vez: entrega el secreto y NO abre sesión
    const setup = await request(server).post('/api/admin/login').send(creds).expect(200);
    expect(setup.body.status).toBe('setup');
    expect(setup.body.otpauthUri).toContain(`secret=${setup.body.secret}`);
    expect(cookieOf(setup)).toBeUndefined();
    await request(server).get('/api/admin/stats').expect(404);

    // Código equivocado no confirma nada
    const step = totpStep();
    await request(server).post('/api/admin/login').send({ ...creds, code: totpCode(setup.body.secret, step - 5) }).expect(401);
    // El secreto guardado no cambia entre intentos
    expect((await request(server).post('/api/admin/login').send(creds).expect(200)).body.secret).toBe(setup.body.secret);

    // Código correcto: activa el 2FA y abre la sesión
    const ok = await request(server).post('/api/admin/login').send({ ...creds, code: totpCode(setup.body.secret, step) }).expect(200);
    expect(ok.body).toMatchObject({ status: 'ok', email: reg.email });
    const cookie = cookieOf(ok)!;
    expect(cookie).toBeTruthy();
    expect(String(ok.headers['set-cookie'])).toMatch(/HttpOnly/);
    expect(String(ok.headers['set-cookie'])).toMatch(/SameSite=Strict/);

    const stats = await request(server).get('/api/admin/stats').set('Cookie', cookie).expect(200);
    expect(stats.body.users.total).toBeGreaterThan(0);
    await request(server).get('/api/admin/session').set('Cookie', cookie).expect(200).expect({ email: reg.email });
    await request(server).put('/api/admin/learn/content').set('Cookie', cookie).send({}).expect(400); // autorizada: llega a validar el cuerpo

    // La sesión sola no concede roles
    await request(server).post('/api/admin/operators').set('Cookie', cookie).send({ email: reg.email }).expect(404);
    // Cookie manipulada
    await request(server).get('/api/admin/stats').set('Cookie', cookie.slice(0, -2) + 'xx').expect(404);

    // Ya con 2FA: pide código, y el mismo código no se puede reutilizar
    expect((await request(server).post('/api/admin/login').send(creds).expect(200)).body).toEqual({ status: 'code' });
    await request(server).post('/api/admin/login').send({ ...creds, code: totpCode(setup.body.secret, step) }).expect(401);
    await request(server).post('/api/admin/login').send({ ...creds, code: totpCode(setup.body.secret, step + 1) }).expect(200);

    // Revocar el rol corta la sesión que ya estaba abierta
    await request(server).post('/api/admin/operators').set('x-admin-token', token).send({ email: reg.email, operator: false }).expect(200);
    await request(server).get('/api/admin/stats').set('Cookie', cookie).expect(404);
    await request(server).post('/api/admin/login').send(creds).expect(401);

    const row = await prisma.user.findUniqueOrThrow({ where: { id: reg.userId } });
    expect(row).toMatchObject({ isOperator: false, totpSecret: null, totpEnabledAt: null });
  });

  it('el secreto TOTP no queda en claro en la base y reiniciar el 2FA pide enrolar de nuevo', async () => {
    const reg = buildRegistration();
    createdUsers.push(reg.userId);
    const server = app.getHttpServer();
    await request(server).post('/api/auth/register').send(reg).expect(201);
    const creds = { email: reg.email, password: reg.password };
    await request(server).post('/api/admin/operators').set('x-admin-token', token).send({ email: reg.email }).expect(200);
    const first = (await request(server).post('/api/admin/login').send(creds).expect(200)).body;
    const stored = await prisma.user.findUniqueOrThrow({ where: { id: reg.userId }, select: { totpSecret: true } });
    expect(Buffer.from(stored.totpSecret!).toString('latin1')).not.toContain(first.secret);

    await request(server).post('/api/admin/login').send({ ...creds, code: totpCode(first.secret, totpStep()) }).expect(200);
    await request(server).post('/api/admin/operators').set('x-admin-token', token).send({ email: reg.email, resetTotp: true }).expect(200);
    const again = (await request(server).post('/api/admin/login').send(creds).expect(200)).body;
    expect(again.status).toBe('setup');
    expect(again.secret).not.toBe(first.secret);

    await request(server).post('/api/admin/operators').set('x-admin-token', token).send({ email: 'no-existe@example.com' }).expect(404);
  });
});
