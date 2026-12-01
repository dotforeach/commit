/** Contenido de un mensaje (lo único que se cifra). */
export interface MessageBody {
  text: string;
}

/** En los privados, el texto cifrado lleva quién, a quién y el ID: así no se puede reusar en otra conversación. */
export interface DirectEnvelope extends MessageBody {
  v: 1;
  id: string;
  from: string;
  to: string;
}

export const MAX_TEXT = 4000;

export function envelope(id: string, from: string, to: string, text: string): DirectEnvelope {
  return { v: 1, id, from, to, text };
}

/** Comprueba que el sobre corresponda al mensaje que lo trae (si no, se descarta). */
export function checkEnvelope(e: unknown, m: { id: string; senderId: string; recipientId: string | null }): string | null {
  const x = e as Partial<DirectEnvelope>;
  if (!x || x.v !== 1 || x.id !== m.id || x.from !== m.senderId || x.to !== m.recipientId || typeof x.text !== 'string') return null;
  return x.text;
}

export function cleanText(raw: string): string {
  return raw.replace(/\r\n/g, '\n').trim().slice(0, MAX_TEXT);
}

/** Separa un flujo SSE en eventos `data:` completos; devuelve los datos y el resto sin terminar. */
export function parseSse(buffer: string): { events: string[]; rest: string } {
  const parts = buffer.split(/\r?\n\r?\n/);
  const rest = parts.pop() ?? '';
  const events = parts
    .map((block) =>
      block
        .split(/\r?\n/)
        .filter((l) => l.startsWith('data:'))
        .map((l) => l.slice(5).replace(/^ /, ''))
        .join('\n'),
    )
    .filter((d) => d.length > 0);
  return { events, rest };
}
