import { randomBytes, randomUUID } from 'node:crypto';
import type { INestApplication } from '@nestjs/common';
import request from 'supertest';
import type { App } from 'supertest/types.js';
import { PrismaService } from '../src/prisma/prisma.service.js';
import { b64, buildRegistration, createTestApp } from './helpers.js';

describe('Usuarios, invitación por @usuario y mensajes (e2e)', () => {
  let app: INestApplication<App>;
  let prisma: PrismaService;
  const users: string[] = [];

  beforeAll(async () => {
    app = (await createTestApp()) as INestApplication<App>;
    prisma = app.get(PrismaService);
  });
  afterAll(async () => {
    await prisma.household.deleteMany({ where: { members: { some: { userId: { in: users } } } } });
    await prisma.user.deleteMany({ where: { id: { in: users } } });
    await app.close();
  });

  async function user(username?: string) {
    const reg = { ...buildRegistration(), ...(username ? { username } : {}) };
    const res = await request(app.getHttpServer()).post('/api/auth/register').send(reg).expect(201);
    users.push(reg.userId);
    return { reg, auth: { Authorization: `Bearer ${res.body.accessToken}` }, hh: `/api/households/${reg.household.id}` };
  }
  const uname = () => `t${randomBytes(5).toString('hex')}`;

  it('nombre de usuario: formato, disponibilidad, único y búsqueda sin email', async () => {
    const s = app.getHttpServer();
    const name = uname();
    const a = await user(name);
    const b = await user();
    expect((await request(s).get('/api/users/username-available').query({ username: name }).set(b.auth)).body.available).toBe(false);
    expect((await request(s).get('/api/users/username-available').query({ username: 'admin' }).set(b.auth)).body.available).toBe(false);
    await request(s).put('/api/me/username').set(b.auth).send({ username: name }).expect(409);
    await request(s).put('/api/me/username').set(b.auth).send({ username: 'A!' }).expect(400);
    const found = (await request(s).get('/api/users/search').query({ q: name.slice(0, 6) }).set(b.auth).expect(200)).body.items;
    expect(found).toEqual([{ username: name, displayName: a.reg.displayName }]);
    await request(s).put('/api/me/discoverable').set(a.auth).send({ discoverable: false }).expect(204);
    expect((await request(s).get('/api/users/search').query({ q: name }).set(b.auth)).body.items).toEqual([]);
    expect((await request(s).get('/api/me').set(a.auth)).body.user).toMatchObject({ username: name, discoverable: false });
  });

  it('invitar por @usuario → aviso → aceptar desde la app; mensajes cifrados del hogar y privados', async () => {
    const s = app.getHttpServer();
    const owner = await user(uname());
    const guestName = uname();
    const guest = await user(guestName);
    const stranger = await user(uname());
    const hid = owner.reg.household.id;

    const inv = await request(s).post(`${owner.hh}/invitations`).set(owner.auth).send({ username: guestName, role: 'MEMBER' }).expect(201);
    expect(inv.body).toMatchObject({ username: guestName, email: null });
    const listed = (await request(s).get(`${owner.hh}/invitations`).set(owner.auth)).body.items;
    expect(listed[0]).toMatchObject({ username: guestName, email: null });
    const mine = (await request(s).get('/api/me/invitations').set(guest.auth).expect(200)).body.items;
    expect(mine).toHaveLength(1);
    await request(s).post(`/api/me/invitations/${inv.body.id}/accept`).set(stranger.auth).expect(404);
    await request(s).post(`/api/me/invitations/${inv.body.id}/accept`).set(guest.auth).expect(200);
    await prisma.householdMember.update({ where: { householdId_userId: { householdId: hid, userId: guest.reg.userId } }, data: { status: 'ACTIVE' } });

    const msg = (extra: object) => ({ id: randomUUID(), payload: b64(randomBytes(40)), ...extra });
    const group = msg({ kind: 'HOUSEHOLD', keyVersion: 1 });
    await request(s).post(`${owner.hh}/messages`).set(owner.auth).send(group).expect(201);
    await request(s).post(`${owner.hh}/messages`).set(owner.auth).send(group).expect(201); // reintento idempotente
    await request(s).post(`${owner.hh}/messages`).set(owner.auth).send(msg({ kind: 'HOUSEHOLD', keyVersion: 2 })).expect(409);
    await request(s).post(`${owner.hh}/messages`).set(owner.auth).send(msg({ kind: 'DIRECT', recipientId: stranger.reg.userId })).expect(404);
    await request(s).post(`${owner.hh}/messages`).set(owner.auth).send(msg({ kind: 'DIRECT', recipientId: guest.reg.userId })).expect(201);
    await request(s).post(`${owner.hh}/messages`).set(stranger.auth).send(msg({ kind: 'HOUSEHOLD', keyVersion: 1 })).expect(404);

    expect((await request(s).get(`${owner.hh}/messages/conversations`).set(guest.auth).expect(200)).body).toEqual({ household: 1, direct: { [owner.reg.userId]: 1 }, total: 2 });
    const chat = (await request(s).get(`${owner.hh}/messages/conversations/household`).set(guest.auth).expect(200)).body.items;
    expect(chat).toHaveLength(1);
    expect(chat[0]).toMatchObject({ id: group.id, payload: group.payload, senderId: owner.reg.userId });
    await request(s).put(`${owner.hh}/messages/conversations/household/read`).set(guest.auth).expect(204);
    expect((await request(s).get(`${owner.hh}/messages/conversations`).set(guest.auth)).body.total).toBe(1);
    await request(s).get(`${owner.hh}/messages/conversations/${owner.reg.userId}`).set(stranger.auth).expect(404);
  });
});
