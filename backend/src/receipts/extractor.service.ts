import { Injectable } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import type { Env } from '../config/env.schema.js';
import { type AiProvider, aiSettings } from './ai-provider.js';
import { AnthropicExtractor } from './anthropic.extractor.js';
import type { ExtractionInput, ReceiptExtractor } from './extraction-prompt.js';
import { OpenRouterExtractor } from './openrouter.client.js';
import type { ReceiptExtraction } from './receipt.schema.js';

/**
 * Extracción de comprobantes con IA. Elige el proveedor según la configuración (AI_PROVIDER) y
 * delega en su implementación; sin la clave del proveedor elegido, la función queda desactivada.
 */
@Injectable()
export class ExtractorService {
  readonly provider: AiProvider | null;
  readonly model: string | null;
  private readonly extractor: ReceiptExtractor | null;

  constructor(config: ConfigService<Env, true>) {
    const env = <K extends keyof Env>(k: K) => config.get(k, { infer: true });
    const { provider, model } = aiSettings({
      AI_PROVIDER: env('AI_PROVIDER'),
      ANTHROPIC_API_KEY: env('ANTHROPIC_API_KEY'),
      OPENROUTER_API_KEY: env('OPENROUTER_API_KEY'),
      EXTRACTION_MODEL: env('EXTRACTION_MODEL'),
      OPENROUTER_MODEL: env('OPENROUTER_MODEL'),
    });
    this.provider = provider;
    this.model = model;
    this.extractor =
      provider === 'anthropic' ? new AnthropicExtractor(env('ANTHROPIC_API_KEY'), model!) : provider === 'openrouter' ? new OpenRouterExtractor(env('OPENROUTER_API_KEY'), model!) : null;
  }

  get configured() {
    return this.extractor !== null;
  }

  extract(input: ExtractionInput): Promise<ReceiptExtraction> {
    if (!this.extractor) throw new Error('Extracción no configurada (falta ANTHROPIC_API_KEY u OPENROUTER_API_KEY)');
    return this.extractor.extract(input);
  }
}
