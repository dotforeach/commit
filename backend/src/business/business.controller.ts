import { Body, Controller, Delete, Get, HttpCode, Module, Param, Post, Put, Query } from '@nestjs/common';
import { CurrentUser } from '@nestjs/authentication';
import { z } from 'zod';
import { deleteQuerySchema } from '../accounts/accounts.schemas.js';
import { HouseholdsModule } from '../households/households.module.js';
import {
  createClientSchema,
  createDocumentSchema,
  documentStatusSchema,
  updateClientSchema,
  updateDocumentSchema,
  type CreateClientInput,
  type CreateDocumentInput,
  type DocumentStatusInput,
  type UpdateClientInput,
  type UpdateDocumentInput,
} from './business.schemas.js';
import { BusinessService } from './business.service.js';

const uuid = { schema: z.uuid() };

/** Negocio (plan Emprendedor): clientes y documentos comerciales cifrados. Nada de esto es facturación fiscal. */
@Controller('households/:householdId/business')
export class BusinessController {
  constructor(private readonly business: BusinessService) {}

  @Get()
  overview(@Param('householdId', uuid) h: string, @CurrentUser('id') u: string) {
    return this.business.overview(h, u);
  }

  @Post('clients')
  createClient(@Param('householdId', uuid) h: string, @Body({ schema: createClientSchema }) b: CreateClientInput, @CurrentUser('id') u: string) {
    return this.business.createClient(h, u, b);
  }

  @Put('clients/:id')
  updateClient(@Param('householdId', uuid) h: string, @Param('id', uuid) id: string, @Body({ schema: updateClientSchema }) b: UpdateClientInput, @CurrentUser('id') u: string) {
    return this.business.updateClient(h, u, id, b);
  }

  @Delete('clients/:id')
  @HttpCode(204)
  async removeClient(@Param('householdId', uuid) h: string, @Param('id', uuid) id: string, @Query({ schema: deleteQuerySchema }) q: z.infer<typeof deleteQuerySchema>, @CurrentUser('id') u: string) {
    await this.business.removeClient(h, u, id, q.expectedRevision);
  }

  @Post('documents')
  createDocument(@Param('householdId', uuid) h: string, @Body({ schema: createDocumentSchema }) b: CreateDocumentInput, @CurrentUser('id') u: string) {
    return this.business.createDocument(h, u, b);
  }

  @Put('documents/:id')
  updateDocument(@Param('householdId', uuid) h: string, @Param('id', uuid) id: string, @Body({ schema: updateDocumentSchema }) b: UpdateDocumentInput, @CurrentUser('id') u: string) {
    return this.business.updateDocument(h, u, id, b);
  }

  @Post('documents/:id/status')
  setStatus(@Param('householdId', uuid) h: string, @Param('id', uuid) id: string, @Body({ schema: documentStatusSchema }) b: DocumentStatusInput, @CurrentUser('id') u: string) {
    return this.business.setStatus(h, u, id, b);
  }

  @Delete('documents/:id')
  @HttpCode(204)
  async removeDocument(@Param('householdId', uuid) h: string, @Param('id', uuid) id: string, @Query({ schema: deleteQuerySchema }) q: z.infer<typeof deleteQuerySchema>, @CurrentUser('id') u: string) {
    await this.business.removeDocument(h, u, id, q.expectedRevision);
  }
}

@Module({ imports: [HouseholdsModule], controllers: [BusinessController], providers: [BusinessService] })
export class BusinessModule {}
