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
- [ ] First real baseline run against the live backend, and an LLM-judge pass for relevance and naturalness.
- [x] Split `live_session_screen.dart`: 1,796 to 339 lines, widgets in `lib/features/live_session/widgets/`.
- [x] `session_engine.dart`: config, answer capture and pure helpers extracted (956 to 876 lines), with tests.
- [ ] `session_engine.dart`: the LLM runner and the model-answer / feedback steps still share state with the engine; split them by phase once there is a regression test per phase.
- [x] Funnel analytics: every step has an event (see `docs/analytics-funnel.md`); names live in `lib/telemetry/events.dart` and are tested. Week-4 return comes from Firebase's retention report.
- [ ] Build the funnel and the dashboards in the Firebase console once a release build is live (cannot be done from the repo).

## 2. Mode 1 upgrade (weeks 2-4)
- [ ] Structured (JSON) feedback: scores per dimension, quoted evidence, rewrite.
- [ ] Every criticism quotes the user's own sentence; reject feedback that does not.
- [ ] Attempt comparison (attempt 1 vs 3) and weakest-skill suggestions.
- [ ] Classify the question type first, with per-type instructions and word limits.
- [ ] Try a stronger model for Mode 1 feedback; keep the cheap model for Mode 2.

## 3. Experience (weeks 4-6)
- [ ] New home: continue practice, interview-date countdown, readiness score, streak.
- [ ] Live screen polish: clear listening / thinking / answering states, font-size control, dark and high-contrast.
- [ ] Onboarding to first answer in under 2 minutes.
- [ ] Accessibility: screen-reader labels, large text, reduced motion.

## 4. Logic and reliability (ongoing)
- [ ] LLM fallback for uncertain question detection; measure precision and recall on real audio.
- [ ] Turn-taking: adjustable silence, visible "I'm done", warning when the interviewer's voice is picked up.
- [ ] Editable transcript before the LLM call; retry for incomplete answers.
- [ ] Backend alerts on provider failure rates; cost per active user.

## 5. Revenue (weeks 5-7, paywall kept)
- [ ] Annual and 30-day sprint plans, optional trial, alongside monthly.
- [ ] Finish Play billing, release keystore, iOS setup.

## 6. Reach (week 8+)
- [ ] Languages (Spanish, Portuguese, French, Hindi), role packs, share cards, coach and university channel.
