import { BadRequestException, Body, Controller, Delete, Get, HttpCode, Param, Post, StreamableFile, UploadedFile, UseInterceptors } from '@nestjs/common';
import { CurrentUser } from '@nestjs/authentication';
import { FileInterceptor } from '@nestjs/platform-express';
import { Throttle } from '@nestjs/throttler';
import { z } from 'zod';
import { createAttachmentSchema, MAX_ATTACHMENT_BYTES, type CreateAttachmentInput } from './attachments.schemas.js';
import { AttachmentsService } from './attachments.service.js';

const uuid = { schema: z.uuid() };

@Controller('households/:householdId/attachments')
export class AttachmentsController {
  constructor(private readonly attachments: AttachmentsService) {}

  @Get()
  list(@Param('householdId', uuid) householdId: string, @CurrentUser('id') userId: string) {
    return this.attachments.list(householdId, userId);
  }

  @Post()
  @Throttle({ default: { ttl: 60_000, limit: 30 } })
  @UseInterceptors(FileInterceptor('file', { limits: { fileSize: MAX_ATTACHMENT_BYTES, files: 1 } }))
  create(
    @Param('householdId', uuid) householdId: string,
    @Body({ schema: createAttachmentSchema }) body: CreateAttachmentInput,
    @UploadedFile() file: { buffer: Buffer<ArrayBuffer> } | undefined,
    @CurrentUser('id') userId: string,
  ) {
    if (!file) throw new BadRequestException('Falta el archivo');
    return this.attachments.create(householdId, userId, body, file.buffer);
  }

  /** El archivo tal como se guardó (cifrado): lo abre el navegador. */
  @Get(':id/content')
  async content(@Param('householdId', uuid) householdId: string, @Param('id', uuid) id: string, @CurrentUser('id') userId: string) {
    return new StreamableFile(await this.attachments.content(householdId, userId, id), { type: 'application/octet-stream' });
  }

  @Delete(':id')
  @HttpCode(204)
  async remove(@Param('householdId', uuid) householdId: string, @Param('id', uuid) id: string, @CurrentUser('id') userId: string) {
    await this.attachments.remove(householdId, userId, id);
  }
}
