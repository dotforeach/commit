import { Body, Controller, Get, HttpCode, Module, Param, Post, Put, Query, Sse } from '@nestjs/common';
import { CurrentUser } from '@nestjs/authentication';
import { Throttle } from '@nestjs/throttler';
import { z } from 'zod';
import { HouseholdsModule } from '../households/households.module.js';
import { NotificationsModule } from '../notifications/notifications.module.js';
import { conversationSchema, listSchema, MessagesService, sendSchema, type SendInput } from './messages.service.js';

const uuid = { schema: z.uuid() };
const conversation = { schema: conversationSchema };

@Controller('households/:householdId/messages')
export class MessagesController {
  constructor(private readonly messages: MessagesService) {}

  @Sse('stream')
  stream(@Param('householdId', uuid) hid: string, @CurrentUser('id') uid: string) {
    return this.messages.stream(hid, uid);
  }

  @Get('conversations')
  conversations(@Param('householdId', uuid) hid: string, @CurrentUser('id') uid: string) {
    return this.messages.conversations(hid, uid);
  }

  @Put('conversations/:conversation/read')
  @HttpCode(204)
  async read(@Param('householdId', uuid) hid: string, @Param('conversation', conversation) c: string, @CurrentUser('id') uid: string) {
    await this.messages.markRead(hid, uid, c);
  }

  @Get('conversations/:conversation')
  list(@Param('householdId', uuid) hid: string, @Param('conversation', conversation) c: string, @Query({ schema: listSchema }) q: z.infer<typeof listSchema>, @CurrentUser('id') uid: string) {
    return this.messages.list(hid, uid, c, q);
  }

  @Post()
  @Throttle({ default: { ttl: 60_000, limit: 60 } })
  send(@Param('householdId', uuid) hid: string, @Body({ schema: sendSchema }) body: SendInput, @CurrentUser('id') uid: string) {
    return this.messages.send(hid, uid, body);
  }
}

@Module({
  imports: [HouseholdsModule, NotificationsModule],
  controllers: [MessagesController],
  providers: [MessagesService],
})
export class MessagesModule {}
