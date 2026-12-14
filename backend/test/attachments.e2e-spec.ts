import { randomBytes, randomUUID } from 'node:crypto';
import type { INestApplication } from '@nestjs/common';
import request from 'supertest';
import type { App } from 'supertest/types.js';
import { PrismaService } from '../src/prisma/prisma.service.js';
import { b64, buildRegistration, createTestApp } from './helpers.js';

const payload = () => b64(randomBytes(70));

describe('Comprobantes (e2e)', () => {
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

  /** Hogar con un ingreso cargado. */
  async function setup() {
    const reg = buildRegistration();
    createdUsers.push(reg.userId);
    const server = app.getHttpServer();
    const res = await request(server).post('/api/auth/register').send(reg).expect(201);
    const auth = { Authorization: `Bearer ${res.body.accessToken}` };
    const hh = `/api/households/${reg.household.id}`;
    const accountId = randomUUID();
    await request(server)
      .post(`${hh}/accounts`)
      .set(auth)
      .send({ id: accountId, ownerUserId: null, type: 'CHECKING', currency: 'ARS', payload: payload(), keyVersion: 1, creditCard: null })
      .expect(201);
    const txId = randomUUID();
    await request(server)
      .post(`${hh}/transactions`)
      .set(auth)
      .send({ items: [{ id: txId, accountId, categoryId: null, type: 'INCOME', date: '2026-12-01', transferGroupId: null, payload: payload(), keyVersion: 1 }] })
      .expect(201);
    const upload = (file: Buffer, owner: Record<string, string> = { transactionId: txId }) =>
      request(server)
        .post(`${hh}/attachments`)
        .set(auth)
        .field({ id: randomUUID(), payload: payload(), keyVersion: '1', ...owner })
        .attach('file', file, 'x.bin');
    return { server, auth, hh, txId, upload };
  }

  it('sube, lista, descarga los mismos bytes y borra', async () => {
    const { server, auth, hh, txId, upload } = await setup();
    const file = randomBytes(1500);
    const created = await upload(file).expect(201);
    expect(created.body).toMatchObject({ transactionId: txId, debtId: null, size: 1500 });
    expect(created.body).not.toHaveProperty('content');

    const list = await request(server).get(`${hh}/attachments`).set(auth).expect(200);
    expect(list.body.items).toEqual([created.body]);

    const downloaded = await request(server)
      .get(`${hh}/attachments/${created.body.id}/content`)
      .set(auth)
      .buffer(true)
      .parse((res, done) => {
        const chunks: Buffer[] = [];
        res.on('data', (c: Buffer) => chunks.push(c));
        res.on('end', () => done(null, Buffer.concat(chunks)));
      })
      .expect(200);
    expect(Buffer.compare(downloaded.body as Buffer, file)).toBe(0);

    await request(server).delete(`${hh}/attachments/${created.body.id}`).set(auth).expect(204);
    expect((await request(server).get(`${hh}/attachments`).set(auth)).body.items).toEqual([]);
  });

  it('rechaza archivos grandes, dueños inexistentes y a otros hogares', async () => {
    const a = await setup();
    const b = await setup();
    await a.upload(randomBytes(5 * 1024 * 1024 + 100)).expect(413);
    await a.upload(randomBytes(10), {}).expect(400);
    await a.upload(randomBytes(10), { transactionId: b.txId }).expect(404);

    const mine = await a.upload(randomBytes(10)).expect(201);
    await request(a.server).get(`${a.hh}/attachments/${mine.body.id}/content`).set(b.auth).expect(404);
    await request(b.server).get(`${b.hh}/attachments/${mine.body.id}/content`).set(b.auth).expect(404);
  });

  it('borrar el movimiento borra sus archivos', async () => {
    const { server, auth, hh, txId, upload } = await setup();
    await upload(randomBytes(10)).expect(201);
    const tx = (await request(server).get(`${hh}/transactions`).set(auth)).body.items[0];
    await request(server).delete(`${hh}/transactions/${txId}`).query({ expectedRevision: tx.revision }).set(auth).expect(204);
    expect(await prisma.attachment.count({ where: { transactionId: txId } })).toBe(0);
  });
});
