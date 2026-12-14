import { AttachmentError, detectType, MAX_FILE_BYTES, prepareFile, safeType } from './attachment-files';

const PDF = [0x25, 0x50, 0x44, 0x46, 0x2d];
const file = (bytes: number[] | Uint8Array<ArrayBuffer>, name: string, type = '') => new File([new Uint8Array(bytes)], name, { type });

describe('archivos de comprobantes', () => {
  it('reconoce PDF e imágenes por su contenido', () => {
    expect(detectType(new Uint8Array(PDF))).toBe('application/pdf');
    expect(detectType(new Uint8Array([0xff, 0xd8, 0xff, 0xe0]))).toBe('image/jpeg');
    expect(detectType(new Uint8Array([0x89, 0x50, 0x4e, 0x47]))).toBe('image/png');
    expect(detectType(new TextEncoder().encode('<html>'))).toBeNull();
  });

  it('rechaza lo que no es PDF ni imagen, aunque lo diga el nombre, y lo que pesa de más', async () => {
    await expect(prepareFile(file([60, 104, 116, 109, 108], 'recibo.pdf', 'application/pdf'))).rejects.toEqual(new AttachmentError('type'));
    const huge = new Uint8Array(MAX_FILE_BYTES + 1);
    huge.set(PDF);
    await expect(prepareFile(file(huge, 'grande.pdf'))).rejects.toEqual(new AttachmentError('size'));
    await expect(prepareFile(file(PDF, 'ok.pdf'))).resolves.toMatchObject({ name: 'ok.pdf', mime: 'application/pdf' });
  });

  it('nunca abre un archivo guardado como HTML o SVG', () => {
    expect(safeType('text/html')).toBe('application/octet-stream');
    expect(safeType('image/svg+xml')).toBe('application/octet-stream');
    expect(safeType('image/png')).toBe('image/png');
  });
});
