# AI service (Cloudflare Worker)

The app never holds an API key. It talks to this Worker, which holds the
Gemini and Groq keys as encrypted secrets and streams answers back.

```
app ──HTTPS──▶ Worker ──▶ Gemini 3.8 Flash ─(busy)─▶ 3.5 Flash-Lite
                  │                                    │(busy)
                  │                                    ▼
                  │                     Groq gpt-oss-120b ─▶ gpt-oss-20b
                  └─ per-install token, daily + per-minute limits
```

## Endpoints

| Method | Path | Body | Returns |
|---|---|---|---|
| GET | `/v1/health` | – | `{ok, providers}` |
| POST | `/v1/register` | `{installId}` | `{token}` (HMAC-signed, valid 90 days) |
| POST | `/v1/chat` | `{system, user, maxOutputTokens, reasoningEffort}` + `Authorization: Bearer <token>` | OpenAI-format SSE stream; `X-Model`, `X-Fallback` headers |

Errors are `{"error":{"kind","message"}}`. The `kind` is one of `quota`,
`rateLimited`, `unauthorized`, `badRequest`, `server` or `network`. A 429
carries `Retry-After`.

## Abuse protection

- Each install registers a random ID once and gets a signed token. Every
  chat call needs that token.
- Each install gets `DEVICE_DAILY_LIMIT` calls per UTC day (default 150) and
  `DEVICE_MINUTE_LIMIT` calls per minute (default 15).
- Each IP address can create `IP_DAILY_REGISTRATIONS` installs per day
  (default 50), which stops someone minting unlimited tokens.
- `GLOBAL_DAILY_LIMIT` is a circuit breaker across all users. It protects
  your keys if something goes wrong.
- Counters live in a Durable Object (SQLite-backed, available on the free
  plan), so the counts are exact.
- Prompt text is never logged.

## Deploy

```sh
cd backend
npm install
npx wrangler login
npx wrangler secret put TOKEN_SECRET    # any long random string
npx wrangler secret put GEMINI_API_KEY  # aistudio.google.com/apikey
npx wrangler secret put GROQ_API_KEY    # console.groq.com/keys
npx wrangler deploy
```

`deploy` prints the URL, for example
`https://ai-interview-api.<you>.workers.dev`. Build the app against it:

```sh
flutter build apk --release --dart-define=BACKEND_URL=https://ai-interview-api.<you>.workers.dev
```

Change the limits or the provider order in `wrangler.jsonc` under `vars`,
then deploy again. Set `PROVIDER_ORDER` to `groq,gemini` to make Groq the
primary.

## Local development

Put the same secrets in `backend/.dev.vars` (git-ignored), then:

```sh
npx wrangler dev            # http://127.0.0.1:8787
npm test                    # unit tests (vitest)
npm run typecheck
```

From the project root, `dart run tool/eval_answers.dart short` scores 48 model
answers through the local Worker.
