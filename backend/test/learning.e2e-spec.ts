import { randomBytes } from 'node:crypto';
import type { INestApplication } from '@nestjs/common';
import request from 'supertest';
import type { App } from 'supertest/types.js';
import { PrismaService } from '../src/prisma/prisma.service.js';
import { b64, buildRegistration, createTestApp } from './helpers.js';

describe('Progreso de Aprende (e2e)', () => {
  let app: INestApplication<App>;
  let prisma: PrismaService;
  const users: string[] = [];

  beforeAll(async () => {
    app = (await createTestApp()) as INestApplication<App>;
    prisma = app.get(PrismaService);
  });
  afterAll(async () => {
    await prisma.user.deleteMany({ where: { id: { in: users } } });
    await app.close();
  });

  async function register() {
    const reg = buildRegistration();
    const res = await request(app.getHttpServer()).post('/api/auth/register').send(reg).expect(201);
    users.push(reg.userId);
    return { userId: reg.userId, auth: { Authorization: `Bearer ${res.body.accessToken}` } };
  }

  it('guarda y devuelve el blob sellado tal cual; cada persona ve solo el suyo', async () => {
    const s = app.getHttpServer();
    const a = await register();
    expect((await request(s).get('/api/me/learning').set(a.auth).expect(200)).body).toEqual({ sealed: null, updatedAt: null });

    const sealed = b64(randomBytes(120));
    await request(s).put('/api/me/learning').set(a.auth).send({ sealed }).expect(204);
    expect((await request(s).get('/api/me/learning').set(a.auth).expect(200)).body.sealed).toBe(sealed);

    // Reescribir reemplaza (una fila por persona)
    const newer = b64(randomBytes(140));
    await request(s).put('/api/me/learning').set(a.auth).send({ sealed: newer }).expect(204);
    expect((await request(s).get('/api/me/learning').set(a.auth).expect(200)).body.sealed).toBe(newer);
    expect(await prisma.learningProgress.count({ where: { userId: a.userId } })).toBe(1);

    const b = await register();
    expect((await request(s).get('/api/me/learning').set(b.auth).expect(200)).body.sealed).toBeNull();
  });

  it('valida el blob y exige sesión', async () => {
    const s = app.getHttpServer();
    const a = await register();
    await request(s).put('/api/me/learning').set(a.auth).send({ sealed: 'no es base64!' }).expect(400);
    await request(s).put('/api/me/learning').set(a.auth).send({ sealed: b64(randomBytes(10)) }).expect(400); // menos que un sello
    await request(s).put('/api/me/learning').set(a.auth).send({ sealed: b64(randomBytes(17 * 1024)) }).expect(400); // demasiado grande
    await request(s).get('/api/me/learning').expect(401);
  });

  it('al eliminar la cuenta se borra el progreso', async () => {
    const s = app.getHttpServer();
    const reg = buildRegistration();
    const res = await request(s).post('/api/auth/register').send(reg).expect(201);
    const auth = { Authorization: `Bearer ${res.body.accessToken}` };
    await request(s).put('/api/me/learning').set(auth).send({ sealed: b64(randomBytes(80)) }).expect(204);
    await request(s).delete('/api/me').set(auth).send({ password: reg.password, confirm: 'ELIMINAR' }).expect(204);
    expect(await prisma.learningProgress.count({ where: { userId: reg.userId } })).toBe(0);
  });
});
