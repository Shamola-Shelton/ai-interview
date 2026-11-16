// Reads an upstream OpenAI-compatible event stream and writes a normalised
// one in the same format, so the app's existing parser keeps working.

export interface UpstreamDelta {
  content: string;
  finishReason: string | null;
  error?: string;
}

export async function* parseUpstream(
  body: ReadableStream<Uint8Array>,
): AsyncGenerator<UpstreamDelta> {
  const decoder = new TextDecoder();
  const reader = body.getReader();
  let buffer = '';
  try {
    for (;;) {
      const { value, done } = await reader.read();
      buffer += done ? decoder.decode() : decoder.decode(value, { stream: true });
      let newline: number;
      while ((newline = buffer.indexOf('\n')) !== -1) {
        const line = buffer.slice(0, newline).trimEnd();
        buffer = buffer.slice(newline + 1);
        const delta = parseLine(line);
        if (delta === 'done') return;
        if (delta) yield delta;
      }
      if (done) break;
    }
    const tail = parseLine(buffer.trim());
    if (tail && tail !== 'done') yield tail;
  } finally {
    reader.releaseLock();
  }
}

function parseLine(line: string): UpstreamDelta | 'done' | null {
  if (!line.startsWith('data:')) return null;
  const payload = line.slice(5).trim();
  if (!payload) return null;
  if (payload === '[DONE]') return 'done';
  let json: any;
  try {
    json = JSON.parse(payload);
  } catch {
    return null;
  }
  if (json?.error) {
    return {
      content: '',
      finishReason: null,
      error: String(json.error.message ?? 'Upstream error'),
    };
  }
  const choice = json?.choices?.[0];
  if (!choice) return null;
  const content = choice.delta?.content;
  return {
    content: typeof content === 'string' ? content : '',
    finishReason: choice.finish_reason ?? null,
  };
}

const encoder = new TextEncoder();

export function chunk(content: string, finishReason: string | null = null): Uint8Array {
  return encoder.encode(
    `data: ${JSON.stringify({ choices: [{ delta: { content }, finish_reason: finishReason }] })}\n\n`,
  );
}

export function errorEvent(message: string): Uint8Array {
  return encoder.encode(`data: ${JSON.stringify({ error: { message } })}\n\n`);
}

export const doneEvent = encoder.encode('data: [DONE]\n\n');
