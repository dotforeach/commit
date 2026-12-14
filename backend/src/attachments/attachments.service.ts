import { BadRequestException, ConflictException, Injectable, NotFoundException } from '@nestjs/common';
import { toBase64 } from '../common/base64.js';
import { HouseholdAccessService } from '../households/household-access.service.js';
import { PrismaService } from '../prisma/prisma.service.js';
import { HOUSEHOLD_QUOTA_BYTES, MAX_PER_OWNER, type CreateAttachmentInput } from './attachments.schemas.js';

/** Todo menos el archivo, que solo se lee al abrirlo. */
const META = { id: true, transactionId: true, debtId: true, payload: true, size: true, keyVersion: true, createdAt: true } as const;

const toDto = <T extends { payload: Uint8Array }>(a: T) => ({ ...a, payload: toBase64(a.payload) });

@Injectable()
export class AttachmentsService {
  constructor(
    private readonly prisma: PrismaService,
    private readonly access: HouseholdAccessService,
  ) {}

  async list(householdId: string, userId: string) {
    await this.access.require(householdId, userId, 'read');
    const rows = await this.prisma.attachment.findMany({ where: { householdId }, select: META, orderBy: { createdAt: 'asc' } });
    return { items: rows.map(toDto) };
  }

  async create(householdId: string, userId: string, input: CreateAttachmentInput, content: Uint8Array<ArrayBuffer>) {
    const { currentKeyVersion } = await this.access.require(householdId, userId, 'write');
    if (input.keyVersion !== currentKeyVersion) throw new ConflictException('La clave del hogar cambió; recargá');
    await this.assertOwner(householdId, input);
    await this.assertRoom(householdId, input, content.length);
    try {
      const row = await this.prisma.attachment.create({ data: { ...input, householdId, content, size: content.length }, select: META });
      return toDto(row);
    } catch (error) {
      if ((error as { code?: string }).code === 'P2002') throw new ConflictException('Ese comprobante ya existe');
      throw error;
    }
  }

  async content(householdId: string, userId: string, id: string) {
    await this.access.require(householdId, userId, 'read');
    const row = await this.prisma.attachment.findFirst({ where: { id, householdId }, select: { content: true } });
    if (!row) throw new NotFoundException('Comprobante no encontrado');
    return row.content;
  }

  async remove(householdId: string, userId: string, id: string) {
    await this.access.require(householdId, userId, 'write');
    const { count } = await this.prisma.attachment.deleteMany({ where: { id, householdId } });
    if (count === 0) throw new NotFoundException('Comprobante no encontrado');
  }

  private async assertOwner(householdId: string, { transactionId, debtId }: CreateAttachmentInput) {
    const where = { id: transactionId ?? debtId, householdId, deletedAt: null };
    const owner = transactionId ? await this.prisma.transaction.findFirst({ where }) : await this.prisma.debt.findFirst({ where });
    if (!owner) throw new NotFoundException(transactionId ? 'Movimiento no encontrado' : 'Deuda no encontrada');
  }

  private async assertRoom(householdId: string, { transactionId, debtId }: CreateAttachmentInput, bytes: number) {
    const attached = await this.prisma.attachment.count({ where: { householdId, ...(transactionId ? { transactionId } : { debtId }) } });
    if (attached >= MAX_PER_OWNER) throw new BadRequestException(`Máximo ${MAX_PER_OWNER} comprobantes por registro`);
    const { _sum } = await this.prisma.attachment.aggregate({ where: { householdId }, _sum: { size: true } });
    if ((_sum.size ?? 0) + bytes > HOUSEHOLD_QUOTA_BYTES) throw new BadRequestException('El hogar llegó al límite de espacio para comprobantes');
  }
}
