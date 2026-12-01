import { checkEnvelope, cleanText, envelope, MAX_TEXT, parseSse } from './message-codec';

describe('message-codec', () => {
  const m = { id: 'm1', senderId: 'a', recipientId: 'b' };

  it('acepta el sobre que corresponde al mensaje', () => {
    expect(checkEnvelope(envelope('m1', 'a', 'b', 'hola'), m)).toBe('hola');
  });

  it('rechaza un sobre reusado en otro mensaje o conversación', () => {
    expect(checkEnvelope(envelope('m2', 'a', 'b', 'x'), m)).toBeNull();
    expect(checkEnvelope(envelope('m1', 'c', 'b', 'x'), m)).toBeNull();
    expect(checkEnvelope(envelope('m1', 'a', 'c', 'x'), m)).toBeNull();
    expect(checkEnvelope({ text: 'x' }, m)).toBeNull();
  });

  it('limpia y recorta el texto', () => {
    expect(cleanText('  hola\r\nmundo  ')).toBe('hola\nmundo');
    expect(cleanText('a'.repeat(MAX_TEXT + 10))).toHaveLength(MAX_TEXT);
  });

  it('separa eventos SSE y guarda lo incompleto', () => {
    const { events, rest } = parseSse('data: {"a":1}\n\n: comentario\n\ndata: {"b":2}\n\ndata: {"c"');
    expect(events).toEqual(['{"a":1}', '{"b":2}']);
    expect(rest).toBe('data: {"c"');
  });
});
