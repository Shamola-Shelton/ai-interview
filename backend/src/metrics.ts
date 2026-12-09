// One data point per AI request, written to Workers Analytics Engine, for
// provider failure rates, fallback rates and cost per active user. Only
// labels and sizes: never prompt or answer text. See
// docs/backend-monitoring.md for the queries and alerts.

export interface MetricsSink {
  writeDataPoint(point: { blobs?: string[]; doubles?: number[]; indexes?: string[] }): void;
}

export interface ChatRecord {
  /** The install's random id; lets cost be divided by active installs. */
  installId: string;
  tier: string;
  /** The model that answered, or the last one tried. */
  model: string;
  /** ok, cut (length), stream_error, or error:<kind>. */
  outcome: string;
  /** 1-based position in the attempt chain; above 1 means a fallback. */
  attempt: number;
  promptChars: number;
  outputChars: number;
  latencyMs: number;
}

/** Writes [record]; metrics must never break a request. */
export function recordChat(sink: MetricsSink | undefined, record: ChatRecord): void {
  if (!sink) return;
  try {
    sink.writeDataPoint({
      indexes: [record.installId],
      blobs: [record.model, record.outcome, record.tier],
      doubles: [record.attempt, record.promptChars, record.outputChars, record.latencyMs],
    });
  } catch {
    // Ignored on purpose.
  }
}
