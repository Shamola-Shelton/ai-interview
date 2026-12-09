# Backend monitoring: AI failure rates and cost per user

Every `/v1/chat` request writes one data point to the Workers Analytics
Engine dataset `ai_interview_chat` (binding `METRICS` in
`backend/wrangler.jsonc`). It holds labels and sizes only, never prompt or
answer text.

| Field | Meaning |
|-------|---------|
| `index1` | install id (random, per install) |
| `blob1` | model that answered (or the last one tried) |
| `blob2` | outcome: `ok`, `cut` (hit the length cap), `stream_error`, `error:<kind>` |
| `blob3` | tier: `fast` (model answers) or `quality` (Mode 1 coaching) |
| `double1` | position in the fallback chain (1 = primary) |
| `double2` | prompt characters |
| `double3` | output characters |
| `double4` | latency to the end of the stream, ms |

Query with the Analytics Engine SQL API (an API token with
"Account Analytics: Read"):

```sh
curl "https://api.cloudflare.com/client/v4/accounts/$ACCOUNT_ID/analytics_engine/sql" \
  -H "Authorization: Bearer $CF_API_TOKEN" --data "<query>"
```

## Queries

Failure and fallback rate per hour (alert when failures > 5% or fallbacks
> 20% for an hour):

```sql
SELECT toStartOfHour(timestamp) AS hour,
       SUM(_sample_interval) AS requests,
       SUM(IF(startsWith(blob2, 'error') OR blob2 = 'stream_error', _sample_interval, 0)) / SUM(_sample_interval) AS failure_rate,
       SUM(IF(double1 > 1, _sample_interval, 0)) / SUM(_sample_interval) AS fallback_rate
FROM ai_interview_chat
WHERE timestamp > NOW() - INTERVAL '1' DAY
GROUP BY hour ORDER BY hour
```

Failures by model and kind:

```sql
SELECT blob1 AS model, blob2 AS outcome, SUM(_sample_interval) AS n
FROM ai_interview_chat
WHERE timestamp > NOW() - INTERVAL '1' DAY AND blob2 != 'ok'
GROUP BY model, outcome ORDER BY n DESC
```

Cost per active install per day. Tokens are estimated as characters / 4;
set the per-million-token prices of each model you use:

```sql
SELECT toStartOfDay(timestamp) AS day,
       COUNT(DISTINCT index1) AS active_installs,
       SUM(_sample_interval * double2) / 4 / 1e6 AS input_mtok,
       SUM(_sample_interval * double3) / 4 / 1e6 AS output_mtok
FROM ai_interview_chat
WHERE timestamp > NOW() - INTERVAL '30' DAY
GROUP BY day ORDER BY day
```

Cost per install = (input_mtok x input price + output_mtok x output price)
/ active_installs. Thinking models also bill reasoning tokens, which this
does not see, so treat it as a floor and check it against the provider's
billing page monthly.

Latency (p50 / p95) by tier:

```sql
SELECT blob3 AS tier, quantileWeighted(0.5)(double4, _sample_interval) AS p50_ms,
       quantileWeighted(0.95)(double4, _sample_interval) AS p95_ms
FROM ai_interview_chat
WHERE timestamp > NOW() - INTERVAL '1' DAY AND blob2 = 'ok'
GROUP BY tier
```

## Alerts

Analytics Engine has no built-in alerting. Two simple options:

1. Grafana (Cloud free tier) with the Analytics Engine SQL data source:
   chart the queries above and add alert rules on `failure_rate > 0.05` and
   `fallback_rate > 0.2`.
2. A scheduled job (GitHub Actions cron, hourly) that runs the first query
   with `curl` and fails the job when a threshold is crossed; GitHub emails
   the failure.

Worker logs (`console.log` of each upstream failure) are in the Cloudflare
dashboard under Workers > ai-interview-api > Logs, with observability on.
