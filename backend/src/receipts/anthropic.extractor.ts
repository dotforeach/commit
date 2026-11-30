import Anthropic from '@anthropic-ai/sdk';
import { betaZodOutputFormat } from '@anthropic-ai/sdk/helpers/beta/zod';
import { Logger } from '@nestjs/common';
import { EXTRACTION_SYSTEM, type ExtractionInput, IMAGE_PROMPT, ocrPrompt, type ReceiptExtractor } from './extraction-prompt.js';
import { receiptExtractionSchema, type ReceiptExtraction } from './receipt.schema.js';

/** Extracción con la API de Anthropic (salida estructurada con Zod y respaldo del servidor). */
export class AnthropicExtractor implements ReceiptExtractor {
  private readonly logger = new Logger(AnthropicExtractor.name);
  private readonly client: Anthropic;

  constructor(
    apiKey: string,
    private readonly model: string,
  ) {
    this.client = new Anthropic({ apiKey });
  }

  async extract(input: ExtractionInput): Promise<ReceiptExtraction> {
    const content: Anthropic.Beta.BetaContentBlockParam[] =
      'ocrText' in input
        ? [{ type: 'text', text: ocrPrompt(input.ocrText) }]
        : [
            { type: 'image', source: { type: 'base64', media_type: input.mediaType, data: input.image.toString('base64') } },
            { type: 'text', text: IMAGE_PROMPT },
          ];
    const response = await this.client.beta.messages.parse({
      model: this.model,
      max_tokens: 4000,
      betas: ['server-side-fallback-2026-07-01'],
      fallbacks: 'default',
      system: EXTRACTION_SYSTEM,
      messages: [{ role: 'user', content }],
      output_config: { format: betaZodOutputFormat(receiptExtractionSchema) },
    });
    if (response.stop_reason === 'refusal') throw new Error('El modelo no procesó el documento');
    if (!response.parsed_output) throw new Error('Respuesta sin datos válidos');
    this.logger.debug(`Extracción: ${response.usage.input_tokens} tokens de entrada, ${response.usage.output_tokens} de salida (${response.model})`);
    return response.parsed_output;
  }
}
