import { Body, ConflictException, Controller, Delete, Get, HttpCode, Module, NotFoundException, Param, Post, Put } from '@nestjs/common';
import { CurrentUser } from '@nestjs/authentication';
import { z } from 'zod';
import { toBase64 } from '../common/base64.js';
import { HouseholdAccessService } from '../households/household-access.service.js';
import { HouseholdsModule } from '../households/households.module.js';
import { PrismaService } from '../prisma/prisma.service.js';
import {
  appendMessagesSchema,
  createConversationSchema,
  MAX_CONVERSATIONS,
  MAX_MESSAGES,
  updateMessageSchema,
  type AppendMessagesInput,
  type CreateConversationInput,
  type UpdateMessageInput,
} from './ai-history.schemas.js';

const uuid = { schema: z.uuid() };

type Row = { id: string; payload: Uint8Array; keyVersion: number; createdAt: Date };
const dto = (r: Row) => ({ id: r.id, payload: toBase64(r.payload), keyVersion: r.keyVersion, createdAt: r.createdAt.toISOString() });
const conversationDto = (c: Row & { updatedAt: Date }) => ({ ...dto(c), updatedAt: c.updatedAt.toISOString() });

/**
 * Historial del asistente de IA, sincronizado entre la web y la app. El asistente corre en el
 * dispositivo con la clave de la persona: aquí solo se guardan y devuelven bytes cifrados.
 * Todo se filtra por dueño: en un hogar compartido nadie ve las conversaciones de otra persona.
 * Basta con poder leer el hogar (un VIEWER también conversa).
 */
@Controller('households/:householdId/ai/conversations')
export class AiHistoryController {
  constructor(
    private readonly prisma: PrismaService,
    private readonly access: HouseholdAccessService,
  ) {}

  @Get()
  async list(@Param('householdId', uuid) householdId: string, @CurrentUser('id') userId: string) {
    await this.access.require(householdId, userId, 'read');
    const rows = await this.prisma.aiConversation.findMany({ where: { householdId, userId }, orderBy: { updatedAt: 'desc' }, take: MAX_CONVERSATIONS });
    return { items: rows.map(conversationDto) };
  }

  @Get(':id')
  async get(@Param('householdId', uuid) householdId: string, @Param('id', uuid) id: string, @CurrentUser('id') userId: string) {
    const conversation = await this.own(householdId, userId, id);
    const messages = await this.prisma.aiMessage.findMany({ where: { conversationId: id }, orderBy: { seq: 'asc' } });
    return { ...conversationDto(conversation), messages: messages.map(dto) };
  }

  @Post()
  async create(@Param('householdId', uuid) householdId: string, @Body({ schema: createConversationSchema }) body: CreateConversationInput, @CurrentUser('id') userId: string) {
    await this.checkKey(householdId, userId, body.keyVersion);
    if ((await this.prisma.aiConversation.count({ where: { householdId, userId } })) >= MAX_CONVERSATIONS) {
      throw new ConflictException('Llegaste al máximo de conversaciones guardadas; borra algunas');
    }
    try {
      return conversationDto(await this.prisma.aiConversation.create({ data: { householdId, userId, ...body } }));
    } catch (e) {
      if ((e as { code?: string }).code === 'P2002') throw new ConflictException('Ya existe una conversación con ese ID');
      throw e;
    }
  }

  @Post(':id/messages')
  async append(@Param('householdId', uuid) householdId: string, @Param('id', uuid) id: string, @Body({ schema: appendMessagesSchema }) body: AppendMessagesInput, @CurrentUser('id') userId: string) {
    await this.own(householdId, userId, id);
    for (const item of body.items) await this.checkKey(householdId, userId, item.keyVersion);
    if ((await this.prisma.aiMessage.count({ where: { conversationId: id } })) + body.items.length > MAX_MESSAGES) {
      throw new ConflictException('La conversación es demasiado larga; empieza una nueva');
    }
    try {
      await this.prisma.$transaction([
        this.prisma.aiMessage.createMany({ data: body.items.map((m) => ({ conversationId: id, ...m })) }),
        this.prisma.aiConversation.update({ where: { id }, data: { updatedAt: new Date() } }),
      ]);
    } catch (e) {
      if ((e as { code?: string }).code === 'P2002') throw new ConflictException('Ya existe un mensaje con ese ID');
      throw e;
    }
    return { count: body.items.length };
  }

  @Put(':id/messages/:messageId')
  @HttpCode(204)
  async update(
    @Param('householdId', uuid) householdId: string,
    @Param('id', uuid) id: string,
    @Param('messageId', uuid) messageId: string,
    @Body({ schema: updateMessageSchema }) body: UpdateMessageInput,
    @CurrentUser('id') userId: string,
  ) {
    await this.own(householdId, userId, id);
    await this.checkKey(householdId, userId, body.keyVersion);
    const { count } = await this.prisma.aiMessage.updateMany({ where: { id: messageId, conversationId: id }, data: body });
    if (count === 0) throw new NotFoundException('Mensaje no encontrado');
  }

  @Delete(':id')
  @HttpCode(204)
  async remove(@Param('householdId', uuid) householdId: string, @Param('id', uuid) id: string, @CurrentUser('id') userId: string) {
    await this.own(householdId, userId, id);
    await this.prisma.aiConversation.delete({ where: { id } });
  }

  @Delete()
  @HttpCode(204)
  async clear(@Param('householdId', uuid) householdId: string, @CurrentUser('id') userId: string) {
    await this.access.require(householdId, userId, 'read');
    await this.prisma.aiConversation.deleteMany({ where: { householdId, userId } });
  }

  /** La conversación ajena no existe (404). */
  private async own(householdId: string, userId: string, id: string) {
    await this.access.require(householdId, userId, 'read');
    const row = await this.prisma.aiConversation.findFirst({ where: { id, householdId, userId } });
    if (!row) throw new NotFoundException('Conversación no encontrada');
    return row;
  }

  private async checkKey(householdId: string, userId: string, version: number) {
    const { currentKeyVersion } = await this.access.require(householdId, userId, 'read');
    if (version !== currentKeyVersion) throw new ConflictException('La clave del hogar cambió; recargá');
  }
}

@Module({ imports: [HouseholdsModule], controllers: [AiHistoryController] })
export class AiHistoryModule {}
