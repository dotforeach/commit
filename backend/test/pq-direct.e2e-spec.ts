import { randomBytes, sign } from 'node:crypto';
import type { INestApplication } from '@nestjs/common';
import request from 'supertest';
import type { App } from 'supertest/types.js';
import { directKeySignedMessage, memberKeySignedMessage } from '../src/auth/member-key-signature.js';
import { PrismaService } from '../src/prisma/prisma.service.js';
import { b64, buildRegistration, createTestApp, PQ, pqWrap } from './helpers.js';

describe('cifrado poscuántico: mensajes privados (e2e)', () => {
  let app: INestApplication<App>;
  let prisma: PrismaService;
  const created: string[] = [];
  const s = () => app.getHttpServer();

  beforeAll(async () => {
    app = (await createTestApp()) as INestApplication<App>;
    prisma = app.get(PrismaService);
  });

  afterAll(async () => {
    await prisma.household.deleteMany({ where: { members: { some: { userId: { in: created } } } } });
    await prisma.user.deleteMany({ where: { id: { in: created } } });
    await app.close();
  });

  async function user(opts: { pq?: boolean } = {}) {
    const reg = buildRegistration(undefined, opts);
    created.push(reg.userId);
    const res = await request(s()).post('/api/auth/register').send(reg).expect(201);
    return { reg, auth: { Authorization: `Bearer ${res.body.accessToken as string}` }, hid: reg.household.id };
  }
  type U = Awaited<ReturnType<typeof user>>;

  const legacyWrap = (u: U, householdId: string, version: number, userId: string) => {
    const wrappedKey = randomBytes(80);
    return { wrappedKey: b64(wrappedKey), signature: b64(sign(null, memberKeySignedMessage(householdId, version, userId, wrappedKey), u.reg.signingPrivateKey)) };
  };

  it('mensajes privados: clave de conversación con X-Wing, firmada por quien la crea', async () => {
    const owner = await user({ pq: true });
    const guest = await user({ pq: true });
    const legacy = await user();
    const hh = `/api/households/${owner.hid}`;
    for (const g of [guest, legacy]) {
      const inv = await request(s()).post(`${hh}/invitations`).set(owner.auth).send({ email: g.reg.email, role: 'MEMBER' }).expect(201);
      await request(s()).post('/api/invitations/accept').set(g.auth).send({ token: inv.body.token }).expect(200);
      const wrap = g === guest ? pqWrap(owner.reg.signingPrivateKey, owner.hid, 1, g.reg.userId) : legacyWrap(owner, owner.hid, 1, g.reg.userId);
      await request(s()).post(`${hh}/members/${g.reg.userId}/key`).set(owner.auth).send({ keys: [{ version: 1, ...wrap }] }).expect(204);
    }
    const dk = (signer: U, recipient: string, other: string) => {
      const wrappedKeyPq = randomBytes(PQ.wrap);
      return { wrappedKeyPq: b64(wrappedKeyPq), signaturePq: b64(sign(null, directKeySignedMessage(owner.hid, recipient, other, wrappedKeyPq), signer.reg.signingPrivateKey)) };
    };
    const o = owner.reg.userId;
    const g = guest.reg.userId;
    const msg = { id: crypto.randomUUID(), kind: 'DIRECT', recipientId: g, payload: b64(randomBytes(64)), keyVersion: 1 };

    // Sin clave todavía: 404 al pedirla y 409 al mandar un mensaje que dice usarla
    await request(s()).get(`${hh}/messages/direct-keys/${g}`).set(owner.auth).expect(404);
    await request(s()).post(`${hh}/messages`).set(owner.auth).send(msg).expect(409);

    // Firma de otra persona o destinatario sin clave poscuántica: rechazado
    await request(s()).post(`${hh}/messages/direct-keys/${g}`).set(owner.auth).send({ mine: dk(guest, o, g), peer: dk(guest, g, o) }).expect(400);
    await request(s()).post(`${hh}/messages/direct-keys/${legacy.reg.userId}`).set(owner.auth).send({ mine: dk(owner, o, legacy.reg.userId), peer: dk(owner, legacy.reg.userId, o) }).expect(400);

    const body = { mine: dk(owner, o, g), peer: dk(owner, g, o) };
    await request(s()).post(`${hh}/messages/direct-keys/${g}`).set(owner.auth).send(body).expect(204);
    // Escribieron a la vez: la segunda alta choca y se usa la que quedó
    await request(s()).post(`${hh}/messages/direct-keys/${o}`).set(guest.auth).send({ mine: dk(guest, g, o), peer: dk(guest, o, g) }).expect(409);

    const theirs = (await request(s()).get(`${hh}/messages/direct-keys/${o}`).set(guest.auth).expect(200)).body;
    expect(theirs).toEqual({ ...body.peer, createdById: o });
    await request(s()).post(`${hh}/messages`).set(owner.auth).send(msg).expect(201);
  });
});
