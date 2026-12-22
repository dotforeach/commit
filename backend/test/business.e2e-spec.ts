import { randomBytes, randomUUID } from 'node:crypto';
import type { INestApplication } from '@nestjs/common';
import request from 'supertest';
import type { App } from 'supertest/types.js';
import { PrismaService } from '../src/prisma/prisma.service.js';
import { b64, buildRegistration, createTestApp } from './helpers.js';

const payload = () => b64(randomBytes(90));

describe('Negocio, Aprende y panel (e2e)', () => {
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
    await prisma.learnContent.deleteMany();
    await app.close();
  });

  async function setup() {
    const reg = buildRegistration();
    createdUsers.push(reg.userId);
    const server = app.getHttpServer();
    const res = await request(server).post('/api/auth/register').send(reg).expect(201);
    const auth = { Authorization: `Bearer ${res.body.accessToken}` };
    return { server, auth, hh: `/api/households/${reg.household.id}/business`, userId: reg.userId };
  }

  const client = () => ({ id: randomUUID(), payload: payload(), keyVersion: 1 });
  const doc = (over: Record<string, unknown> = {}) => ({ id: randomUUID(), clientId: null, kind: 'INVOICE', issueDate: '2026-12-01', dueDate: '2026-12-15', currency: 'USD', payload: payload(), keyVersion: 1, ...over });

  it('documentos: borrador sin número, numeración consecutiva al emitir y ciclo de vida', async () => {
    const { server, auth, hh } = await setup();
    const c = client();
    await request(server).post(`${hh}/clients`).set(auth).send(c).expect(201);
    const d1 = await request(server).post(`${hh}/documents`).set(auth).send(doc({ clientId: c.id })).expect(201);
    const d2 = await request(server).post(`${hh}/documents`).set(auth).send(doc()).expect(201);
    expect(d1.body).toMatchObject({ status: 'DRAFT', number: null });

    // Se emite d2 primero: recibe el 1 (el número sale al emitir, no al crear)
    const s2 = await request(server).post(`${hh}/documents/${d2.body.id}/status`).set(auth).send({ expectedRevision: d2.body.revision, status: 'SENT' }).expect(201);
    const s1 = await request(server).post(`${hh}/documents/${d1.body.id}/status`).set(auth).send({ expectedRevision: d1.body.revision, status: 'SENT' }).expect(201);
    expect([s2.body.number, s1.body.number]).toEqual([1, 2]);

    // Una cotización lleva su propia numeración
    const q = await request(server).post(`${hh}/documents`).set(auth).send(doc({ kind: 'QUOTE' })).expect(201);
    const qs = await request(server).post(`${hh}/documents/${q.body.id}/status`).set(auth).send({ expectedRevision: q.body.revision, status: 'SENT' }).expect(201);
    expect(qs.body.number).toBe(1);

    // Transiciones inválidas
    await request(server).post(`${hh}/documents/${s1.body.id}/status`).set(auth).send({ expectedRevision: s1.body.revision, status: 'ACCEPTED' }).expect(400);
    // Revisión vieja
    await request(server).post(`${hh}/documents/${s1.body.id}/status`).set(auth).send({ expectedRevision: d1.body.revision, status: 'PAID' }).expect(409);
    // Cobrar con payload nuevo
    const paid = await request(server).post(`${hh}/documents/${s1.body.id}/status`).set(auth).send({ expectedRevision: s1.body.revision, status: 'PAID', payload: payload(), keyVersion: 1 }).expect(201);
    expect(paid.body).toMatchObject({ status: 'PAID', number: 2 });

    // Lo emitido no se edita ni se borra
    await request(server).put(`${hh}/documents/${s1.body.id}`).set(auth).send({ expectedRevision: paid.body.revision, ...doc() , id: undefined }).expect(409);
    await request(server).delete(`${hh}/documents/${s1.body.id}`).query({ expectedRevision: paid.body.revision }).set(auth).expect(409);

    const overview = await request(server).get(hh).set(auth).expect(200);
    expect(overview.body.entitled).toBe(true);
    expect(overview.body.documents).toHaveLength(3);
    expect(overview.body.clients).toHaveLength(1);
  });

  it('borrador: se edita y se borra; el cliente borrado no borra sus documentos', async () => {
    const { server, auth, hh } = await setup();
    const c = client();
    const cc = await request(server).post(`${hh}/clients`).set(auth).send(c).expect(201);
    const d = await request(server).post(`${hh}/documents`).set(auth).send(doc({ clientId: c.id })).expect(201);
    const { id: _id, ...fields } = doc({ clientId: c.id, currency: 'USD' });
    const upd = await request(server).put(`${hh}/documents/${d.body.id}`).set(auth).send({ expectedRevision: d.body.revision, ...fields }).expect(200);
    await request(server).delete(`${hh}/clients/${c.id}`).query({ expectedRevision: cc.body.revision }).set(auth).expect(204);
    const after = await request(server).get(hh).set(auth).expect(200);
    expect(after.body.clients).toHaveLength(0);
    expect(after.body.documents[0].clientId).toBe(c.id); // la referencia queda; el nombre va copiado dentro del documento
    await request(server).delete(`${hh}/documents/${d.body.id}`).query({ expectedRevision: upd.body.revision }).set(auth).expect(204);
    expect((await request(server).get(hh).set(auth)).body.documents).toHaveLength(0);
  });

  it('perfil del negocio: uno por hogar', async () => {
    const { server, auth, hh } = await setup();
    await request(server).post(`${hh}/clients`).set(auth).send({ ...client(), isIssuer: true }).expect(201);
    await request(server).post(`${hh}/clients`).set(auth).send({ ...client(), isIssuer: true }).expect(409);
    const o = await request(server).get(hh).set(auth).expect(200);
    expect(o.body.clients.filter((c: { isIssuer: boolean }) => c.isIssuer)).toHaveLength(1);
  });

  it('otro usuario no ve ni toca el negocio ajeno', async () => {
    const a = await setup();
    const b = await setup();
    await request(a.server).post(`${a.hh}/clients`).set(a.auth).send(client()).expect(201);
    await request(b.server).get(a.hh).set(b.auth).expect(404);
    await request(b.server).post(`${a.hh}/clients`).set(b.auth).send(client()).expect(404);
  });

  it('plan: con suscripciones exigidas, sin plan Emprendedor lee pero no escribe', async () => {
    const { server, auth, hh, userId } = await setup();
    const service = app.get((await import('../src/business/business.service.js')).BusinessService) as unknown as { config: { get: (k: string) => unknown } };
    const original = service.config.get.bind(service.config);
    service.config.get = (k: string) => (k === 'SUBSCRIPTIONS_ENFORCED' ? true : original(k));
    try {
      expect((await request(server).get(hh).set(auth).expect(200)).body.entitled).toBe(false);
      await request(server).post(`${hh}/clients`).set(auth).send(client()).expect(403);
      await prisma.subscription.create({ data: { userId, plan: 'MONTHLY', status: 'ACTIVE', currentPeriodEnd: new Date(Date.now() + 864e5) } });
      await request(server).post(`${hh}/clients`).set(auth).send(client()).expect(403); // el plan personal no incluye Negocio
      await prisma.subscription.update({ where: { userId }, data: { plan: 'BUSINESS_MONTHLY' } });
      await request(server).post(`${hh}/clients`).set(auth).send(client()).expect(201);
    } finally {
      service.config.get = original;
    }
  });

  it('Aprende: contenido público (código → base de datos), progreso en claro y unión', async () => {
    const { server, auth } = await setup();
    const content = await request(server).get('/api/learn/content').expect(200);
    expect(content.body.articles.length).toBeGreaterThan(10);
    const slug = content.body.articles[0].slug;
    await request(server).get('/api/me/learning/completed').set(auth).expect(200).expect({ completed: [] });
    await request(server).put('/api/me/learning/completed').set(auth).send({ completed: [slug] }).expect(200).expect({ completed: [slug] });
    const merged = await request(server).put('/api/me/learning/completed').set(auth).send({ completed: [content.body.articles[1].slug, slug] }).expect(200);
    expect(merged.body.completed).toHaveLength(2);
    await request(server).put('/api/me/learning/completed').set(auth).send({ completed: ['Mal Slug!'] }).expect(400);
  });

  it('panel: sin token 404; con token, estadísticas sin datos cifrados y edición del contenido', async () => {
    const config = app.get((await import('@nestjs/config')).ConfigService) as { get: (k: string) => unknown };
    const original = config.get.bind(config);
    const token = 'x'.repeat(30);
    config.get = (k: string) => (k === 'ADMIN_TOKEN' ? token : original(k));
    try {
      const { server } = await setup();
      await request(server).get('/api/admin/stats').expect(404);
      await request(server).get('/api/admin/stats').set('x-admin-token', 'otro-token-distinto-123456789').expect(404);
      const stats = await request(server).get('/api/admin/stats').set('x-admin-token', token).expect(200);
      expect(stats.body.users.total).toBeGreaterThan(0);
      expect(stats.body.list[0].email).toMatch(/^.{2}\*\*\*@/);
      expect(JSON.stringify(stats.body)).not.toMatch(/payload/);
      const html = await request(server).get('/api/admin/panel').expect(200);
      expect(html.headers['content-type']).toContain('text/html');

      const current = (await request(server).get('/api/learn/content').expect(200)).body;
      const edited = structuredClone(current);
      edited.articles[0].title = 'Título editado sin desplegar';
      await request(server).put('/api/admin/learn/content').send(edited).expect(404);
      await request(server).put('/api/admin/learn/content').set('x-admin-token', token).send(edited).expect(200);
      expect((await request(server).get('/api/learn/content')).body.articles[0].title).toBe('Título editado sin desplegar');
      const bad = structuredClone(edited);
      bad.quizzes['no-existe'] = bad.quizzes[bad.articles[0].slug];
      await request(server).put('/api/admin/learn/content').set('x-admin-token', token).send(bad).expect(400);
    } finally {
      config.get = original;
    }
  });
});
