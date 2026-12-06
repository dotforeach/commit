import { randomBytes, sign } from 'node:crypto';
import type { INestApplication } from '@nestjs/common';
import request from 'supertest';
import type { App } from 'supertest/types.js';
import { memberKeySignedMessage } from '../src/auth/member-key-signature.js';
import { PrismaService } from '../src/prisma/prisma.service.js';
import { keyUpdateSignedMessage, type KeyUpdateFields } from '../src/users/key-update-signature.js';
import { b64, buildRegistration, createTestApp, PQ, pqKey, pqWrap } from './helpers.js';

describe('cifrado poscuántico: claves y envoltorios (e2e)', () => {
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

  /** Arma y firma un PUT /me/keys con los campos indicados (Buffers). */
  function keysUpdate(u: U, fields: KeyUpdateFields & { pqPublicKey?: Buffer; pqPublicKeySignature?: Buffer }, signer = u.reg.signingPrivateKey) {
    const signature = sign(null, keyUpdateSignedMessage(u.reg.userId, 1, fields), signer);
    const body: Record<string, unknown> = { keyVersion: 1, signature: b64(signature) };
    for (const [k, v] of Object.entries(fields)) if (v instanceof Uint8Array) body[k] = b64(v);
    return body;
  }

  const legacyWrap = (u: U, householdId: string, version: number, userId: string) => {
    const wrappedKey = randomBytes(80);
    return { wrappedKey: b64(wrappedKey), signature: b64(sign(null, memberKeySignedMessage(householdId, version, userId, wrappedKey), u.reg.signingPrivateKey)) };
  };

  it('una cuenta nueva nace poscuántica: solo envoltorio X-Wing, sin el clásico', async () => {
    const u = await user({ pq: true });
    const me = (await request(s()).get('/api/me').set(u.auth).expect(200)).body;
    expect(me.keys.pqPublicKey).toBe(u.reg.keys.pq!.pqPublicKey);
    expect(me.keys.pqRecoveryEncryptedSeed).toBe(u.reg.keys.pq!.pqRecoveryEncryptedSeed);
    const [mk] = me.households[0].memberKeys;
    expect(mk.wrappedKey).toBeNull();
    expect(mk.wrappedKeyPq).toBe(u.reg.household.memberKey.wrappedKeyPq);
    expect(me.households[0].currentKeyPqOnly).toBe(true);
  });

  it('el registro rechaza una clave X-Wing no firmada por su dueña o un envoltorio del formato equivocado', async () => {
    const reg = buildRegistration(undefined, { pq: true });
    const other = buildRegistration();
    const forged = { ...reg, keys: { ...reg.keys, pq: { ...reg.keys.pq!, pqPublicKeySignature: b64(sign(null, Buffer.from('x'), other.signingPrivateKey)) } } };
    await request(s()).post('/api/auth/register').send(forged).expect(400);
    // Migración completa desde el inicio: el envoltorio clásico solo no alcanza
    const legacyOnly = { ...reg, household: { ...reg.household, memberKey: buildRegistration().household.memberKey } };
    await request(s()).post('/api/auth/register').send(legacyOnly).expect(400);
  });

  it('migración: clave X-Wing → envoltorio propio → semilla con la frase → se borran los envoltorios viejos', async () => {
    const u = await user();
    const k = pqKey(u.reg.signingPrivateKey, u.reg.userId);
    const seed = randomBytes(PQ.seed);

    // 1) Publica la clave (firmada) y la semilla sellada con la clave de descifrado
    const step1 = await request(s()).put('/api/me/keys').set(u.auth).send(keysUpdate(u, { ...k, pqEncryptedSeed: seed })).expect(200);
    expect(step1.body).toEqual({ pqComplete: false });

    // 2) Vuelve a envolver su clave de hogar: con la frase sin sellar todavía, hacen falta los dos formatos
    const onlyPq = { householdId: u.hid, version: 1, ...pqWrap(u.reg.signingPrivateKey, u.hid, 1, u.reg.userId) };
    await request(s()).put('/api/me/member-keys').set(u.auth).send({ items: [onlyPq] }).expect(400);
    const both = { ...onlyPq, ...legacyWrap(u, u.hid, 1, u.reg.userId) };
    expect((await request(s()).put('/api/me/member-keys').set(u.auth).send({ items: [both] }).expect(200)).body).toEqual({ pqComplete: false });

    // 3) Sella la semilla con la frase: migración completa, el envoltorio X25519 se borra
    const step3 = await request(s()).put('/api/me/keys').set(u.auth).send(keysUpdate(u, { pqRecoveryEncryptedSeed: randomBytes(PQ.seed) })).expect(200);
    expect(step3.body).toEqual({ pqComplete: true });
    const row = await prisma.householdMemberKey.findUniqueOrThrow({ where: { householdId_version_userId: { householdId: u.hid, version: 1, userId: u.reg.userId } } });
    expect(row.wrappedKey).toBeNull();
    expect(row.signature).toBeNull();
    expect(Buffer.from(row.wrappedKeyPq!).toString('base64')).toBe(both.wrappedKeyPq);

    // La versión actual estuvo envuelta con X25519: no es "solo poscuántica" hasta rotar
    const before = (await request(s()).get('/api/me').set(u.auth).expect(200)).body;
    expect(before.households[0].currentKeyPqOnly).toBe(false);
    await request(s())
      .post(`/api/households/${u.hid}/keys/rotate`)
      .set(u.auth)
      .send({ version: 2, memberKeys: [{ userId: u.reg.userId, ...pqWrap(u.reg.signingPrivateKey, u.hid, 2, u.reg.userId) }] })
      .expect(201);
    const after = (await request(s()).get('/api/me').set(u.auth).expect(200)).body;
    expect(after.households[0]).toMatchObject({ currentKeyVersion: 2, currentKeyPqOnly: true });

    // Ya activa: no se puede reemplazar la clave, y cambiar la clave de descifrado exige volver a sellar la semilla
    const k2 = pqKey(u.reg.signingPrivateKey, u.reg.userId);
    await request(s()).put('/api/me/keys').set(u.auth).send(keysUpdate(u, { ...k2, pqEncryptedSeed: seed })).expect(409);
    const passphrase = { encryptedPrivateKeys: randomBytes(137), kdfSalt: randomBytes(16), kdfParams: { alg: 'argon2id13', opsLimit: 3, memLimit: 128 * 1024 * 1024 } };
    const { encryptedPrivateKeys: _e, kdfSalt: _k, ...noSeed } = keysUpdate(u, passphrase);
    const sentNoSeed = { ...noSeed, passphrase: { encryptedPrivateKeys: b64(passphrase.encryptedPrivateKeys), kdfSalt: b64(passphrase.kdfSalt), kdfParams: passphrase.kdfParams } };
    await request(s()).put('/api/me/keys').set(u.auth).send(sentNoSeed).expect(400);
  });

  it('nadie más puede publicar o firmar la clave X-Wing de una persona', async () => {
    const u = await user();
    const intruder = await user();
    // Clave firmada por otra Ed25519
    const foreign = pqKey(intruder.reg.signingPrivateKey, u.reg.userId);
    await request(s()).put('/api/me/keys').set(u.auth).send(keysUpdate(u, { ...foreign, pqEncryptedSeed: randomBytes(PQ.seed) })).expect(400);
    // Pedido entero firmado por otra persona (aunque la clave esté bien firmada): 403
    const k = pqKey(u.reg.signingPrivateKey, u.reg.userId);
    await request(s()).put('/api/me/keys').set(u.auth).send(keysUpdate(u, { ...k, pqEncryptedSeed: randomBytes(PQ.seed) }, intruder.reg.signingPrivateKey)).expect(403);
    // Sin clave publicada no se puede sellar una semilla
    await request(s()).put('/api/me/keys').set(u.auth).send(keysUpdate(u, { pqRecoveryEncryptedSeed: randomBytes(PQ.seed) })).expect(400);
    expect((await prisma.userKeys.findUniqueOrThrow({ where: { userId: u.reg.userId } })).pqPublicKey).toBeNull();
  });

  it('dar acceso a un hogar exige el formato que corresponde a quien recibe', async () => {
    const owner = await user();
    const guest = await user({ pq: true });
    const hh = `/api/households/${owner.hid}`;
    const inv = await request(s()).post(`${hh}/invitations`).set(owner.auth).send({ email: guest.reg.email, role: 'MEMBER' }).expect(201);
    await request(s()).post('/api/invitations/accept').set(guest.auth).send({ token: inv.body.token }).expect(200);

    const members = (await request(s()).get(`${hh}/members`).set(owner.auth).expect(200)).body.items;
    const g = members.find((m: { userId: string }) => m.userId === guest.reg.userId);
    expect(g.pqComplete).toBe(true);
    expect(g.pqPublicKey).toBe(guest.reg.keys.pq!.pqPublicKey);

    // Migración completa: el envoltorio clásico solo no sirve
    await request(s()).post(`${hh}/members/${guest.reg.userId}/key`).set(owner.auth).send({ keys: [{ version: 1, ...legacyWrap(owner, owner.hid, 1, guest.reg.userId) }] }).expect(400);
    // Firma poscuántica de otra persona: tampoco
    await request(s()).post(`${hh}/members/${guest.reg.userId}/key`).set(owner.auth).send({ keys: [{ version: 1, ...pqWrap(guest.reg.signingPrivateKey, owner.hid, 1, guest.reg.userId) }] }).expect(400);
    await request(s()).post(`${hh}/members/${guest.reg.userId}/key`).set(owner.auth).send({ keys: [{ version: 1, ...pqWrap(owner.reg.signingPrivateKey, owner.hid, 1, guest.reg.userId) }] }).expect(204);
    const row = await prisma.householdMemberKey.findUniqueOrThrow({ where: { householdId_version_userId: { householdId: owner.hid, version: 1, userId: guest.reg.userId } } });
    expect(row.wrappedKey).toBeNull();
    expect(row.wrappedKeyPq).not.toBeNull();

    // Rotación: cada uno en su formato (dueña clásica, invitado poscuántico)
    await request(s())
      .post(`${hh}/keys/rotate`)
      .set(owner.auth)
      .send({
        version: 2,
        memberKeys: [
          { userId: owner.reg.userId, ...legacyWrap(owner, owner.hid, 2, owner.reg.userId) },
          { userId: guest.reg.userId, ...pqWrap(owner.reg.signingPrivateKey, owner.hid, 2, guest.reg.userId) },
        ],
      })
      .expect(201);
    // La dueña todavía recibe el formato clásico: esta versión no es "solo poscuántica"
    const me = (await request(s()).get('/api/me').set(owner.auth).expect(200)).body;
    expect(me.households.find((h: { id: string }) => h.id === owner.hid)).toMatchObject({ currentKeyVersion: 2, currentKeyPqOnly: false });
  });
});
