import { randomBytes, randomUUID } from 'node:crypto';
import type { INestApplication } from '@nestjs/common';
import request from 'supertest';
import type { App } from 'supertest/types.js';
import { PrismaService } from '../src/prisma/prisma.service.js';
import { b64, buildRegistration, createTestApp } from './helpers.js';

const item = () => ({ id: randomUUID(), payload: b64(randomBytes(90)), keyVersion: 1 });

describe('Historial del asistente (e2e)', () => {
  let app: INestApplication<App>;
  let prisma: PrismaService;
  const createdUsers: string[] = [];

  beforeAll(async () => {
    app = (await createTestApp()) as INestApplication<App>;
    prisma = app.get(PrismaService);
  });

  afterAll(async () => {
    await prisma.household.deleteMany({ where: { members: { some: { userId: { in: createdUsers } } } } });
    await prisma.user.deleteMany({ where: { id: { in: createdUsers } } });
    await app.close();
  });

  async function setup() {
    const reg = buildRegistration();
    createdUsers.push(reg.userId);
    const server = app.getHttpServer();
    const res = await request(server).post('/api/auth/register').send(reg).expect(201);
    const auth = { Authorization: `Bearer ${res.body.accessToken}` };
    return { server, auth, url: `/api/households/${reg.household.id}/ai/conversations` };
  }

  it('guarda una conversación, agrega y corrige mensajes en orden, y se borra', async () => {
    const { server, auth, url } = await setup();
    const c = item();
    await request(server).post(url).set(auth).send(c).expect(201);
    const [q, a, q2] = [item(), item(), item()];
    await request(server).post(`${url}/${c.id}/messages`).set(auth).send({ items: [q, a] }).expect(201);
    await request(server).post(`${url}/${c.id}/messages`).set(auth).send({ items: [q2] }).expect(201);
    const changed = item();
    await request(server).put(`${url}/${c.id}/messages/${a.id}`).set(auth).send({ payload: changed.payload, keyVersion: 1 }).expect(204);

    const got = await request(server).get(`${url}/${c.id}`).set(auth).expect(200);
    expect(got.body.messages.map((m: { id: string }) => m.id)).toEqual([q.id, a.id, q2.id]);
    expect(got.body.messages[1].payload).toBe(changed.payload);
    expect((await request(server).get(url).set(auth).expect(200)).body.items).toHaveLength(1);

    await request(server).delete(`${url}/${c.id}`).set(auth).expect(204);
    await request(server).get(`${url}/${c.id}`).set(auth).expect(404);
    expect(await prisma.aiMessage.count({ where: { conversationId: c.id } })).toBe(0);
  });

  it('nadie más la ve, ni otra cuenta ni sin sesión', async () => {
    const owner = await setup();
    const other = await setup();
    const c = item();
    await request(owner.server).post(owner.url).set(owner.auth).send(c).expect(201);
    await request(owner.server).get(`${owner.url}/${c.id}`).set(other.auth).expect(404);
    await request(owner.server).post(`${owner.url}/${c.id}/messages`).set(other.auth).send({ items: [item()] }).expect(404);
    await request(owner.server).delete(`${owner.url}/${c.id}`).set(other.auth).expect(404);
    await request(other.server).get(`${other.url}/${c.id}`).set(other.auth).expect(404);
    await request(owner.server).get(owner.url).expect(401);
    // La clave vieja se rechaza
    await request(owner.server).post(owner.url).set(owner.auth).send({ ...item(), keyVersion: 2 }).expect(409);
  });

  it('borrar todo solo borra lo propio', async () => {
    const a = await setup();
    const b = await setup();
    await request(a.server).post(a.url).set(a.auth).send(item()).expect(201);
    await request(b.server).post(b.url).set(b.auth).send(item()).expect(201);
    await request(a.server).delete(a.url).set(a.auth).expect(204);
    expect((await request(a.server).get(a.url).set(a.auth)).body.items).toEqual([]);
    expect((await request(b.server).get(b.url).set(b.auth)).body.items).toHaveLength(1);
  });
});
