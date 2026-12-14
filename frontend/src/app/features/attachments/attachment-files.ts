/** Qué archivos se aceptan como comprobante. Funciones puras, salvo la reducción de fotos. */
export const MAX_FILE_BYTES = 5 * 1024 * 1024;
export const ACCEPTED_TYPES = ['application/pdf', 'image/jpeg', 'image/png', 'image/webp'] as const;
export type AcceptedType = (typeof ACCEPTED_TYPES)[number];

/** Las fotos más pesadas que esto se achican: se siguen leyendo y ocupan mucho menos. */
const SHRINK_OVER_BYTES = 1.5 * 1024 * 1024;
const MAX_IMAGE_SIDE = 2200;

export interface PreparedFile {
  name: string;
  mime: AcceptedType;
  bytes: Uint8Array<ArrayBuffer>;
}

export class AttachmentError extends Error {
  constructor(readonly reason: 'type' | 'size') {
    super(reason);
  }
}

/** El tipo según el contenido: el nombre y lo que declare el navegador no alcanzan. */
export function detectType(bytes: Uint8Array): AcceptedType | null {
  const has = (offset: number, ...signature: number[]) => signature.every((b, i) => bytes[offset + i] === b);
  if (has(0, 0x25, 0x50, 0x44, 0x46)) return 'application/pdf';
  if (has(0, 0xff, 0xd8, 0xff)) return 'image/jpeg';
  if (has(0, 0x89, 0x50, 0x4e, 0x47)) return 'image/png';
  if (has(0, 0x52, 0x49, 0x46, 0x46) && has(8, 0x57, 0x45, 0x42, 0x50)) return 'image/webp';
  return null;
}

/**
 * Tipo con el que se abre un archivo guardado. Los datos los escribió otro dispositivo (o miembro del
 * hogar): fuera de la lista, nunca se abre como algo que el navegador ejecute (p. ej. HTML).
 */
export const safeType = (mime: string) => (ACCEPTED_TYPES.includes(mime as AcceptedType) ? mime : 'application/octet-stream');

export async function prepareFile(file: File): Promise<PreparedFile> {
  let blob: Blob = file;
  let name = file.name;
  let mime = detectType(new Uint8Array(await file.slice(0, 12).arrayBuffer()));
  if (!mime) throw new AttachmentError('type');
  if (mime !== 'application/pdf' && file.size > SHRINK_OVER_BYTES) {
    const smaller = await shrink(file);
    if (smaller && smaller.size < file.size) {
      blob = smaller;
      mime = 'image/jpeg';
      name = name.replace(/\.\w+$/, '') + '.jpg';
    }
  }
  if (blob.size > MAX_FILE_BYTES) throw new AttachmentError('size');
  return { name: name.slice(-120), mime, bytes: new Uint8Array(await blob.arrayBuffer()) };
}

/** null si este navegador no puede procesar la imagen: se guarda la original. */
async function shrink(file: File): Promise<Blob | null> {
  try {
    const image = await createImageBitmap(file, { imageOrientation: 'from-image' });
    const scale = Math.min(1, MAX_IMAGE_SIDE / Math.max(image.width, image.height));
    const canvas = document.createElement('canvas');
    canvas.width = Math.round(image.width * scale);
    canvas.height = Math.round(image.height * scale);
    const context = canvas.getContext('2d')!;
    context.fillStyle = '#fff'; // JPEG no tiene transparencia
    context.fillRect(0, 0, canvas.width, canvas.height);
    context.drawImage(image, 0, 0, canvas.width, canvas.height);
    image.close();
    return await new Promise((resolve) => canvas.toBlob(resolve, 'image/jpeg', 0.85));
  } catch {
    return null;
  }
}
