# Analytics funnel

Anonymous events through Firebase Analytics, sent only from release builds and
only while "Send anonymous crash reports" is on (Settings). Every event is a
label or a count. **Never** a CV, a question, an answer or feedback text. All
names live in `lib/telemetry/events.dart`; `test/unit/events_test.dart` checks
that each one is valid for Firebase and described here.

## The funnel, in order

| Step | Event | Parameters |
|------|-------|------------|
| Installed | `first_open` (Firebase sends this itself) | |
| Finished the tour | `onboarding_done` | `next` (`home` or `first_question`) |
| Added a CV | `cv_added` | `via`: import, paste |
| Added a job | `job_added` | |
| Started practising | `practice_started` | `mode`, `input`, `cv_only`, `source` (`setup`, `practise_again` or `question_pack`) |
| **First value**: got an answer or feedback | `answer_received` | `mode`, `kind` (answer, refined, feedback), `grounded`, `qtype` (question type label, e.g. `behavioural`) |
| Saw the paywall | `paywall_shown` | `reason`: manual, limit |
| Left the paywall | `paywall_closed` | `premium`: 1 if now premium |
| Subscribed | `subscribed` | `plan`: monthly, yearly, sprint |

In Firebase, build the funnel from these events in this order. "First value" is
the first `answer_received` for a user. Week-4 return needs no event: use
Firebase's retention report (users active again 4 weeks after `first_open`).

## Sessions and health

| Event | When | Parameters |
|-------|------|------------|
| `session_finished` | a practice session ends (once) | `mode`, `questions`, `llm_calls` |
| `llm_error` | an AI request failed | `kind`: the error kind only, never the message |
| `guide_hidden` | the home checklist was hidden | `steps_done` |
| `question_check` | the LLM was asked about an interviewer line the rules missed | `result` (`yes`, `no`) |
| `answer_corrected` | the user fixed a transcript and had it coached again | `mode` |
| `progress_shared` | a progress card was shared (score, streak, countdown only) | |
| `code_redeemed` | an access code unlocked Premium | (none: the code is not logged) |

## What to look at first

- Drop-off between `onboarding_done` and `cv_added`: people who skip the CV get
  general answers, the weakest first impression.
- Time from `practice_started` to the first `answer_received`: the product
  working or not.
- `llm_error` by `kind` against `answer_received`: reliability in one ratio.
- `paywall_shown` with `reason` = limit, then `paywall_closed` with
  `premium` = 1: how well the free limit converts.
- `session_finished` `questions` and `llm_calls`: cost per session.

## Adding an event

1. Add the constant to `Events` (and to `Events.all`).
2. Describe it in this file.
3. Send it with `telemetry.event(Events.name, {...})`, labels and counts only.
