import { BadRequestException, ConflictException, ForbiddenException, Injectable, NotFoundException } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import type { BusinessClient, BusinessDocument } from '../generated/prisma/client.js';
import { toBase64 } from '../common/base64.js';
import { toIsoDate } from '../common/sync.js';
import type { Env } from '../config/env.schema.js';
import { HouseholdAccessService } from '../households/household-access.service.js';
import { PrismaService } from '../prisma/prisma.service.js';
import { canTransition } from './business.rules.js';
import type { CreateClientInput, CreateDocumentInput, DocumentStatusInput, UpdateClientInput, UpdateDocumentInput } from './business.schemas.js';

const BUSINESS_PLANS = ['BUSINESS_MONTHLY', 'BUSINESS_YEARLY'];

const clientDto = (c: BusinessClient) => ({ id: c.id, isIssuer: c.isIssuer, payload: toBase64(c.payload), keyVersion: c.keyVersion, revision: c.revision.toString() });
const docDto = (d: BusinessDocument) => ({
  id: d.id,
  clientId: d.clientId,
  kind: d.kind,
  status: d.status,
  number: d.number,
  issueDate: toIsoDate(d.issueDate),
  dueDate: d.dueDate ? toIsoDate(d.dueDate) : null,
  currency: d.currency,
  payload: toBase64(d.payload),
  keyVersion: d.keyVersion,
  revision: d.revision.toString(),
});

@Injectable()
export class BusinessService {
  constructor(
    private readonly prisma: PrismaService,
    private readonly access: HouseholdAccessService,
    private readonly config: ConfigService<Env, true>,
  ) {}

  /** Si la persona tiene el plan Emprendedor vigente (en desarrollo, sin SUBSCRIPTIONS_ENFORCED, siempre). */
  async entitled(userId: string): Promise<boolean> {
    if (!this.config.get('SUBSCRIPTIONS_ENFORCED', { infer: true })) return true;
    const sub = await this.prisma.subscription.findUnique({ where: { userId } });
    return !!sub && sub.status === 'ACTIVE' && sub.currentPeriodEnd >= new Date() && BUSINESS_PLANS.includes(sub.plan);
  }

  /** Leer siempre se puede (con el plan vencido el negocio queda de solo lectura); escribir exige el plan. */
  private async writer(householdId: string, userId: string) {
    const ctx = await this.access.require(householdId, userId, 'write');
    if (!(await this.entitled(userId))) throw new ForbiddenException('Necesitas el plan Emprendedor para crear o cambiar documentos');
    return ctx;
  }

  async overview(householdId: string, userId: string) {
    await this.access.require(householdId, userId, 'read');
    const [clients, documents] = await Promise.all([
      this.prisma.businessClient.findMany({ where: { householdId, deletedAt: null }, orderBy: { createdAt: 'asc' } }),
      this.prisma.businessDocument.findMany({ where: { householdId, deletedAt: null }, orderBy: { createdAt: 'asc' } }),
    ]);
    return { entitled: await this.entitled(userId), clients: clients.map(clientDto), documents: documents.map(docDto) };
  }

  // ── Clientes ──
  async createClient(householdId: string, userId: string, input: CreateClientInput) {
    const { currentKeyVersion } = await this.writer(householdId, userId);
    if (input.keyVersion !== currentKeyVersion) throw new ConflictException('La clave del hogar cambió; recargá');
    if (input.isIssuer && (await this.prisma.businessClient.findFirst({ where: { householdId, isIssuer: true, deletedAt: null }, select: { id: true } }))) {
      throw new ConflictException('Este hogar ya tiene el perfil de su negocio');
    }
    try {
      return clientDto(await this.prisma.businessClient.create({ data: { householdId, ...input } }));
    } catch (e) {
      if ((e as { code?: string }).code === 'P2002') throw new ConflictException('Ya existe un cliente con ese ID');
      throw e;
    }
  }

  async updateClient(householdId: string, userId: string, id: string, input: UpdateClientInput) {
    const { currentKeyVersion } = await this.writer(householdId, userId);
    if (input.keyVersion !== currentKeyVersion) throw new ConflictException('La clave del hogar cambió; recargá');
    const { expectedRevision, ...data } = input;
    const { count } = await this.prisma.businessClient.updateMany({ where: { id, householdId, revision: expectedRevision, deletedAt: null }, data });
    if (count === 0) {
      const exists = await this.prisma.businessClient.findFirst({ where: { id, householdId, deletedAt: null }, select: { id: true } });
      if (!exists) throw new NotFoundException('Cliente no encontrado');
      throw new ConflictException('El cliente cambió mientras lo editabas; recargá');
    }
    return clientDto(await this.prisma.businessClient.findFirstOrThrow({ where: { id, householdId } }));
  }

  /** Borrar un cliente no borra sus documentos: quedan sin cliente (el nombre ya va copiado en cada documento). */
  async removeClient(householdId: string, userId: string, id: string, expectedRevision: bigint) {
    await this.writer(householdId, userId);
    const { count } = await this.prisma.businessClient.updateMany({ where: { id, householdId, revision: expectedRevision, deletedAt: null }, data: { deletedAt: new Date() } });
    if (count === 0) throw new ConflictException('El cliente no existe o cambió; recargá');
  }

  // ── Documentos ──
  async createDocument(householdId: string, userId: string, input: CreateDocumentInput) {
    const { currentKeyVersion } = await this.writer(householdId, userId);
    await this.validate(householdId, currentKeyVersion, input);
    try {
      return docDto(await this.prisma.businessDocument.create({ data: { householdId, status: 'DRAFT', number: null, ...input } }));
    } catch (e) {
      if ((e as { code?: string }).code === 'P2002') throw new ConflictException('Ya existe un documento con ese ID');
      throw e;
    }
  }

  async updateDocument(householdId: string, userId: string, id: string, input: UpdateDocumentInput) {
    const { currentKeyVersion } = await this.writer(householdId, userId);
    await this.validate(householdId, currentKeyVersion, input);
    const { expectedRevision, ...data } = input;
    const { count } = await this.prisma.businessDocument.updateMany({ where: { id, householdId, status: 'DRAFT', revision: expectedRevision, deletedAt: null }, data });
    if (count === 0) await this.notEditable(householdId, id);
    return docDto(await this.prisma.businessDocument.findFirstOrThrow({ where: { id, householdId } }));
  }

  /** Solo un borrador se borra; lo emitido se anula. */
  async removeDocument(householdId: string, userId: string, id: string, expectedRevision: bigint) {
    await this.writer(householdId, userId);
    const { count } = await this.prisma.businessDocument.updateMany({ where: { id, householdId, status: 'DRAFT', revision: expectedRevision, deletedAt: null }, data: { deletedAt: new Date() } });
    if (count === 0) await this.notEditable(householdId, id);
  }

  /** Cambia el estado. Al emitir (DRAFT → SENT) asigna el número consecutivo, de forma atómica. */
  async setStatus(householdId: string, userId: string, id: string, input: DocumentStatusInput) {
    const { currentKeyVersion } = await this.writer(householdId, userId);
    if (input.payload && input.keyVersion !== currentKeyVersion) throw new ConflictException('La clave del hogar cambió; recargá');
    if (input.payload && !input.keyVersion) throw new BadRequestException('Falta la versión de clave del contenido');
    const updated = await this.prisma.$transaction(async (tx) => {
      const doc = await tx.businessDocument.findFirst({ where: { id, householdId, deletedAt: null } });
      if (!doc) throw new NotFoundException('Documento no encontrado');
      if (doc.revision !== input.expectedRevision) throw new ConflictException('El documento cambió mientras lo editabas; recargá');
      if (!canTransition(doc.kind, doc.status, input.status)) throw new BadRequestException(`No se puede pasar de ${doc.status} a ${input.status}`);
      let number = doc.number;
      if (doc.status === 'DRAFT') {
        const counter = await tx.businessCounter.upsert({
          where: { householdId_kind: { householdId, kind: doc.kind } },
          create: { householdId, kind: doc.kind, next: 2 },
          update: { next: { increment: 1 } },
        });
        number = counter.next - 1;
      }
      return tx.businessDocument.update({ where: { id }, data: { status: input.status, number, ...(input.payload ? { payload: input.payload, keyVersion: input.keyVersion } : {}) } });
    });
    return docDto(updated);
  }

  private async validate(householdId: string, currentKeyVersion: number, input: { keyVersion: number; currency: string; clientId: string | null }) {
    if (input.keyVersion !== currentKeyVersion) throw new ConflictException('La clave del hogar cambió; recargá');
    if (!(await this.prisma.currency.findUnique({ where: { code: input.currency } }))) throw new BadRequestException('Moneda desconocida');
    if (input.clientId && !(await this.prisma.businessClient.findFirst({ where: { id: input.clientId, householdId, deletedAt: null }, select: { id: true } }))) {
      throw new BadRequestException('Cliente inexistente en este hogar');
    }
  }

  private async notEditable(householdId: string, id: string): Promise<never> {
    const d = await this.prisma.businessDocument.findFirst({ where: { id, householdId, deletedAt: null }, select: { status: true } });
    if (!d) throw new NotFoundException('Documento no encontrado');
    if (d.status !== 'DRAFT') throw new ConflictException('Un documento emitido no se edita ni se borra: anúlalo y crea otro');
    throw new ConflictException('El documento cambió mientras lo editabas; recargá');
  }
}
