# World-class plan

Status: in progress. Step 1 started (grounded by default, done).

Decisions
- Mode 2 flow does not change: listen, stream a model answer, user taps Next.
- The paywall stays as it is (free minutes per day, then Premium).
- Answers are **grounded in the user's CV by default**. "Creative examples"
  (invented details) is an opt-in on the practice setup screen.

## 1. Foundations (weeks 1-2)
- [x] Grounded by default; "Answer source" toggle on the setup screen for both modes.
- [x] 200-question eval set across roles and CV quality, with a baseline comparison that fails on regressions (`tool/eval/dataset.dart`, `tool/eval_answers.dart`).
- [x] LLM-judge pass for relevance and naturalness: `dart run tool/eval_answers.dart --judge` (rubric and parser in `lib/eval/answer_judge.dart`; `judgedRelevant` and `judgedNatural` join the regression gate when both runs were judged).
- [ ] First real baseline run against the live backend (needs the deployed backend: run it with and without `--judge` and keep both summaries as baselines).
- [x] Split `live_session_screen.dart`: 1,796 to 339 lines, widgets in `lib/features/live_session/widgets/`.
- [x] `session_engine.dart`: config, answer capture and pure helpers extracted (956 to 876 lines), with tests.
- [x] `session_engine.dart` split by phase where it pays: the LLM runner (one request at a time, cancel-safe) is `lib/session/llm_runner.dart` and reading the coach's feedback (scores, grounding warnings) is `lib/session/feedback_review.dart`, each with its own tests (`test/unit/session_phases_test.dart`). Listening, questions, model answer and answering stay in the engine, covered by `session_engine_test.dart`, because they share the live pipeline's state.
- [x] Funnel analytics: every step has an event (see `docs/analytics-funnel.md`); names live in `lib/telemetry/events.dart` and are tested. Week-4 return comes from Firebase's retention report.
- [ ] Build the funnel and the dashboards in the Firebase console once a release build is live (cannot be done from the repo).

## 2. Mode 1 upgrade (weeks 2-4)
- [x] Structured feedback: scores per dimension, quoted evidence, rewrite. Labelled lines rather than JSON, so it still streams (`lib/llm/coach_feedback.dart`).
- [x] Quotes are checked against what the user said; a quote the model made up is never shown as theirs.
- [x] Attempt comparison (first vs latest scored attempt, per dimension).
- [x] Weakest-skill suggestions across sessions: Home's "Practise next" card names the weakest skill with one tip and lists the lowest-scoring recent questions; one tap starts a Mode 1 attempt at that question.
- [x] Question type classified (`lib/llm/question_type.dart`): drives the model-answer tactic, tells the coach what a strong answer of that type looks like and the length to aim for, and is reported as a label on `answer_received`.
- [x] Mode 1 feedback asks the backend for the "quality" tier (stronger Gemini model first, `GEMINI_QUALITY_MODELS`), falling back to the usual chain; Mode 2 stays on the fast model. Compare with `tool/eval_feedback.dart` once deployed.

## 3. Experience (weeks 4-6)
- [x] New home: practice-score card with interview-date countdown, streak and daily goal (derived from stored coach scores; framed as practice, not a prediction). "Practise next" restarts weak questions in one tap; the Start button stays pinned on each tab.
- [x] Live screen polish: thinking vs writing states, a next-step hint, app-wide text size, theme mode and high contrast (Settings > Appearance).
- [x] Onboarding to first answer in under 2 minutes: "Try one question now" at the end of the tour makes a profile if needed and opens a Mode 1 answer to "Tell me about yourself."
- [x] Accessibility: 48 px tap targets, labelled controls and WCAG text contrast checked by `test/widget/accessibility_test.dart` in light, dark and high contrast; reduced motion respected (pulse, tour, splash); text size setting.

## 4. Logic and reliability (ongoing)
- [x] LLM fallback for missed questions: an interviewer line of 5+ words the rules skip is checked once with a 5-token YES/NO call after 2.5 s of quiet (`question_check` event). Keyword detector measured on a labelled set (`tool/eval/detector_cases.dart`): precision 100%, recall 89%, gated in tests.
- [ ] Measure precision and recall on real interview audio (needs recordings; run them through Settings > Test transcription).
- [x] Turn-taking: adjustable silence (setup screen), visible "I'm done", and a notice when an answer repeats the question or has interviewer-only phrases (a recording still playing).
- [x] "Edit what I said" after feedback fixes misheard words and coaches the same attempt again (`answer_corrected` event). Answers under 5 words are not sent for feedback automatically: Retry question or ask for feedback anyway.
- [x] Backend metrics per AI request (model, outcome, fallback position, sizes, latency) in Analytics Engine, with queries for failure rate, fallback rate, latency and cost per active install (`docs/backend-monitoring.md`).
- [ ] Set up the alert rules (Grafana or an hourly cron) once deployed; needs a Cloudflare API token.

## 5. Revenue (weeks 5-7, paywall kept)
- [x] Annual (existing) and a 30-day "interview sprint" pass (Play prepaid plan, `premium_sprint`), alongside monthly; free trials shown with the price after them when an offer has one. Paywall unchanged otherwise.
- [ ] Console work only you can do: create the products and the optional trial offer (`docs/play-billing-setup.md`), create the release keystore and upload, App Store setup (`docs/ios-codemagic-setup.md`). The code for all three is in place.

## 6. Reach (week 8+)
- [x] Languages: answers and coaching in Spanish, Portuguese, French or Hindi (Settings > Practice language). Speech recognition stays English-only, so those are typed; the session says so.
- [ ] Multilingual speech recognition (needs non-English on-device models, tested on real audio).
- [x] Role packs: 12 curated packs (`lib/questions/question_packs.dart`), the target role's pack first; a question starts a session on it in either mode.
- [x] Share cards: Home's progress card shares a picture with the practice score, streak and countdown only (`progress_shared` event).
- [x] Coach and university channel: access codes (`docs/coach-university-channel.md`). A coach or careers office gets a code with a number of seats and days; students enter it in Settings > Have an access code? and get Premium. Codes are a backend secret, seats are counted per install, and the event `code_redeemed` carries no code.
- [ ] Issue the first codes and sell them (pricing and outreach are yours to decide).
