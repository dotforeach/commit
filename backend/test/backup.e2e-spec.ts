import { randomBytes, randomUUID } from 'node:crypto';
import type { INestApplication } from '@nestjs/common';
import request from 'supertest';
import type { App } from 'supertest/types.js';
import { PrismaService } from '../src/prisma/prisma.service.js';
import { b64, buildRegistration, createTestApp } from './helpers.js';

const payload = () => b64(randomBytes(64));

describe('Respaldo del hogar: exportar e importar (e2e)', () => {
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

  async function register() {
    const reg = buildRegistration();
    const res = await request(app.getHttpServer()).post('/api/auth/register').send(reg).expect(201);
    users.push(reg.userId);
    return { reg, auth: { Authorization: `Bearer ${res.body.accessToken}` }, hh: `/api/households/${reg.household.id}` };
  }

  async function withData() {
    const u = await register();
    const s = app.getHttpServer();
    const account = randomUUID();
    await request(s).post(`${u.hh}/accounts`).set(u.auth).send({ id: account, ownerUserId: null, type: 'CHECKING', currency: 'USD', payload: payload(), keyVersion: 1, creditCard: null }).expect(201);
    const category = u.reg.categories.find((c) => c.kind === 'EXPENSE' && c.parentId === null)!.id;
    const tx = { id: randomUUID(), accountId: account, categoryId: category, type: 'EXPENSE', status: 'CLEARED', date: '2026-11-20', transferGroupId: null, payload: payload(), keyVersion: 1 };
    await request(s).post(`${u.hh}/transactions`).set(u.auth).send({ items: [tx] }).expect(201);
    return { ...u, account, category, tx };
  }

  it('exporta solo filas cifradas del hogar, con las columnas permitidas', async () => {
    const u = await withData();
    const { body } = await request(app.getHttpServer()).get(`${u.hh}/backup`).set(u.auth).expect(200);
    expect(body).toMatchObject({ format: 'commit-backup-raw', version: 1, currentKeyVersion: 1 });
    expect(body.tables.accounts).toHaveLength(1);
    expect(body.tables.accounts[0]).toMatchObject({ id: u.account, type: 'CHECKING', currency: 'USD', keyVersion: 1 });
    expect(body.tables.accounts[0]).not.toHaveProperty('householdId');
    expect(body.tables.transactions[0]).toMatchObject({ id: u.tx.id, accountId: u.account, payload: u.tx.payload });
    expect(body.tables.categories.length).toBeGreaterThan(0);
  });

  it('restaurar en el mismo hogar no duplica nada (idempotente)', async () => {
    const u = await withData();
    const s = app.getHttpServer();
    const { body } = await request(s).get(`${u.hh}/backup`).set(u.auth).expect(200);
    const r = await request(s).post(`${u.hh}/backup/restore`).set(u.auth).send({ table: 'transactions', rows: body.tables.transactions }).expect(200);
    expect(r.body).toEqual({ inserted: 0, skipped: 1 });
  });

  it('restaura en otro hogar respetando el orden, las referencias y las personas', async () => {
    const src = await withData();
    const dst = await register();
    const s = app.getHttpServer();
    const { body } = await request(s).get(`${src.hh}/backup`).set(src.auth).expect(200);
    // El navegador asigna IDs nuevos al importar en OTRO hogar (los originales siguen en uso)
    const account = { ...body.tables.accounts[0], id: randomUUID() };
    const dstCategory = dst.reg.categories.find((c) => c.kind === 'EXPENSE' && c.parentId === null)!.id;
    const tx = { ...body.tables.transactions[0], id: randomUUID(), accountId: account.id, categoryId: dstCategory };

    // Antes de la cuenta, el movimiento no se puede restaurar (su cuenta no existe en este hogar)
    await request(s).post(`${dst.hh}/backup/restore`).set(dst.auth).send({ table: 'transactions', rows: [tx] }).expect(400);
    // Tampoco se puede apuntar a una cuenta de OTRO hogar
    await request(s).post(`${dst.hh}/backup/restore`).set(dst.auth).send({ table: 'transactions', rows: [{ ...tx, accountId: src.account }] }).expect(400);

    await request(s).post(`${dst.hh}/backup/restore`).set(dst.auth).send({ table: 'accounts', rows: [account] }).expect(200, { inserted: 1, skipped: 0 });
    await request(s).post(`${dst.hh}/backup/restore`).set(dst.auth).send({ table: 'transactions', rows: [tx] }).expect(200, { inserted: 1, skipped: 0 });

    const restored = await prisma.transaction.findUniqueOrThrow({ where: { id: tx.id } });
    expect(restored.householdId).toBe(dst.reg.household.id);
    expect(restored.createdById).toBe(dst.reg.userId); // quien lo creó no es miembro de este hogar
  });

  it('valida columnas, versión de clave, tabla y sesión', async () => {
    const u = await register();
    const s = app.getHttpServer();
    const row = { id: randomUUID(), ownerUserId: null, type: 'CHECKING', currency: 'USD', payload: payload(), keyVersion: 1 };
    await request(s).post(`${u.hh}/backup/restore`).set(u.auth).send({ table: 'accounts', rows: [{ ...row, keyVersion: 2 }] }).expect(400);
    await request(s).post(`${u.hh}/backup/restore`).set(u.auth).send({ table: 'accounts', rows: [{ ...row, id: 'no-es-uuid' }] }).expect(400);
    await request(s).post(`${u.hh}/backup/restore`).set(u.auth).send({ table: 'users', rows: [row] }).expect(400);
    await request(s).post(`${u.hh}/backup/restore`).set(u.auth).send({ table: 'accounts', rows: [{ ...row, type: 'NO_EXISTE' }] }).expect(400);
    await request(s).post(`${u.hh}/backup/restore`).send({ table: 'accounts', rows: [row] }).expect(401);
    // Columnas no permitidas se ignoran (no se puede elegir el hogar ni la revisión)
    const other = await register();
    const ok = await request(s).post(`${u.hh}/backup/restore`).set(u.auth).send({ table: 'accounts', rows: [{ ...row, householdId: other.reg.household.id, revision: 999 }] });
    expect(ok.status).toBe(200);
    expect((await prisma.account.findUniqueOrThrow({ where: { id: row.id } })).householdId).toBe(u.reg.household.id);
  });

  it('otro usuario no puede leer ni restaurar en un hogar ajeno', async () => {
    const a = await register();
    const b = await register();
    await request(app.getHttpServer()).get(`${a.hh}/backup`).set(b.auth).expect(404);
    await request(app.getHttpServer()).post(`${a.hh}/backup/restore`).set(b.auth).send({ table: 'accounts', rows: [{ id: randomUUID(), ownerUserId: null, type: 'CASH', currency: 'USD', payload: payload(), keyVersion: 1 }] }).expect(404);
  });
});
