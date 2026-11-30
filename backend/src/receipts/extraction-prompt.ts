import type { ReceiptExtraction } from './receipt.schema.js';

/** Instrucciones de extracción: las mismas para todos los proveedores de IA. */
export const EXTRACTION_SYSTEM = `Lees facturas, recibos, comprobantes de pago y estados de cuenta de Panamá y devuelves sus datos.
- La moneda en Panamá es el dólar (USD); "B/." (balboa) equivale a USD.
- El ITBMS es el impuesto al consumo.
- Fechas en formato AAAA-MM-DD. Si el documento usa dd/mm/aaaa, conviértelo.
- Montos con punto decimal, sin símbolos ni separadores de miles.
- category es una categoría genérica del gasto según el comercio y los productos.
- Si un dato no aparece o no es legible, usa null. No inventes datos.`;

/** Con OCR propio a la IA le llega solo el texto; sin OCR, la imagen. */
export type ExtractionInput = { ocrText: string } | { image: Buffer; mediaType: 'image/jpeg' | 'image/png' | 'image/webp' };

export const ocrPrompt = (ocrText: string) => `Texto leído por OCR de una factura (puede tener errores de lectura):\n\n${ocrText}`;
export const IMAGE_PROMPT = 'Extrae los datos de este documento.';

/** Un proveedor de IA capaz de extraer los datos de un comprobante. */
export interface ReceiptExtractor {
  extract(input: ExtractionInput): Promise<ReceiptExtraction>;
}
