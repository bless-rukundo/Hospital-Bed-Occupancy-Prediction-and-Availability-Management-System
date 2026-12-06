// A small client for an AI model with the common "chat completions" format.
// Works with OpenRouter (free models) and with Ollama on this PC; only .env changes:
//   OpenRouter: AI_BASE_URL=https://openrouter.ai/api/v1   OPENROUTER_API_KEY=<your key>
//   Ollama:     AI_BASE_URL=http://localhost:11434/v1      (no key needed)
// AI_MODELS is a comma-separated list. If a model is busy or unavailable, the next one is tried.
// Every model's output then goes through the SAME SQL guard and read-only Oracle transaction.

export class AiError extends Error {
  constructor(message: string, public status: number) {
    super(message);
  }
}

const baseUrl = () => (process.env.AI_BASE_URL ?? "https://openrouter.ai/api/v1").replace(/\/$/, "");
const models = () => (process.env.AI_MODELS ?? "nvidia/nemotron-3.5-super-vl:free,google/gemma-4-31b-it:free").split(",").map((m) => m.trim()).filter(Boolean);
const usesOpenRouter = () => baseUrl().includes("openrouter.ai");

export function aiConfigProblem(): string | null {
  if (usesOpenRouter() && !process.env.OPENROUTER_API_KEY) return "The chatbot needs OPENROUTER_API_KEY in app/api/.env";
  if (models().length === 0) return "The chatbot needs AI_MODELS in app/api/.env";
  return null;
}

// Status codes where trying the next model can help: model missing, busy, rate-limited, or down.
const TRY_NEXT = new Set([404, 408, 429, 500, 502, 503, 504]);

export type Turn = { role: "user" | "assistant"; content: string };

export async function askModel(system: string, turns: Turn[], json: boolean): Promise<{ text: string; model: string }> {
  let lastError: AiError | undefined;
  for (const model of models()) {
    const response = await fetch(`${baseUrl()}/chat/completions`, {
      method: "POST",
      signal: AbortSignal.timeout(90_000),
      headers: {
        "content-type": "application/json",
        ...(process.env.OPENROUTER_API_KEY && usesOpenRouter()
          ? { authorization: `Bearer ${process.env.OPENROUTER_API_KEY}` } : {}),
      },
      body: JSON.stringify({
        model,
        temperature: json ? 0 : 0.4,
        max_tokens: 2000,              // room for a full explanation (some free providers default lower)   // SQL: always the same; written answers: a little natural variation
        messages: [{ role: "system", content: system }, ...turns],
        ...(json ? { response_format: { type: "json_object" } } : {}),
      }),
    }).catch((e: Error) => {
      throw new AiError(`Cannot reach the AI service (${e.message}).`, 502);
    });

    const body = await response.json().catch(() => ({}));
    if (response.ok) {
      const text = body?.choices?.[0]?.message?.content;
      if (typeof text === "string" && text.trim() !== "") return { text: text.trim(), model };
      lastError = new AiError(`The model ${model} returned an empty answer.`, 502);
      continue;
    }
    const reason = body?.error?.message ?? `HTTP ${response.status}`;
    lastError = new AiError(`The AI service refused the request (${response.status}): ${reason}`,
      response.status === 401 ? 502 : response.status === 429 ? 503 : 502);
    console.log(`ai: ${model} failed with ${response.status}: ${reason}`);
    if (!TRY_NEXT.has(response.status)) break;   // e.g. 401 wrong key: another model will not help
  }
  throw lastError ?? new AiError("No AI model is configured.", 503);
}
