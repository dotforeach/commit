import { Body, Controller, Get, HttpCode, Module, Param, Post } from '@nestjs/common';
import { CurrentUser } from '@nestjs/authentication';
import { Throttle } from '@nestjs/throttler';
import { z } from 'zod';
import { HouseholdsModule } from '../households/households.module.js';
import { BackupService, restoreSchema, type RestoreInput } from './backup.service.js';

const uuid = { schema: z.uuid() };

/** Exportar e importar los datos del hogar (siempre cifrados; ver BackupService). */
@Controller('households/:householdId/backup')
export class BackupController {
  constructor(private readonly backup: BackupService) {}

  @Get()
  @Throttle({ default: { ttl: 60_000, limit: 10 } })
  export(@Param('householdId', uuid) householdId: string, @CurrentUser('id') userId: string) {
    return this.backup.export(householdId, userId);
  }

  @Post('restore')
  @HttpCode(200)
  @Throttle({ default: { ttl: 60_000, limit: 600 } })
  restore(@Param('householdId', uuid) householdId: string, @CurrentUser('id') userId: string, @Body({ schema: restoreSchema }) body: RestoreInput) {
    return this.backup.restore(householdId, userId, body);
  }
}

@Module({
  imports: [HouseholdsModule],
  controllers: [BackupController],
  providers: [BackupService],
})
export class BackupModule {}
