import { Module } from '@nestjs/common';
import { HouseholdsModule } from '../households/households.module.js';
import { AttachmentsController } from './attachments.controller.js';
import { AttachmentsService } from './attachments.service.js';

@Module({ imports: [HouseholdsModule], controllers: [AttachmentsController], providers: [AttachmentsService] })
export class AttachmentsModule {}
