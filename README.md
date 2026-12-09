# AI Interview

A Flutter app for **practising** job interviews. Play a recorded or mock
interview on your computer and keep your phone nearby. The app listens,
transcribes the interviewer's questions **on the phone**, and then either
coaches your spoken answer (Mode 1) or gives you a tailored model answer to
study (Mode 2). Output is text on screen.

> **Rehearsal only.** This app is for practice with recorded or mock
> interviews. It is **not** for use during real interviews. The notice is shown
> at onboarding, on the setup and live-session screens, and in the privacy
> screen.

Platform: **Android** first (minSdk 24). iOS builds through Codemagic
(`docs/ios-codemagic-setup.md`).

## Quick start

Requirements: Flutter 3.47+ (stable), Dart 3.13+, Android SDK with NDK and
CMake (sherpa-onnx ships native libraries).

```sh
flutter pub get
dart run build_runner build   # regenerates lib/storage/database.g.dart
flutter analyze
flutter test
flutter run                   # on an arm64 Android phone
```

1. Run the backend (`backend/`, a Cloudflare Worker that holds the AI keys
   and counts free practice time; see `backend/README.md`), locally with
   `cd backend && npx wrangler dev` or deployed, and run the app with
   `--dart-define=BACKEND_URL=...` (for example `http://10.0.2.2:8787` for a
   local Worker from the Android emulator).
2. Create a profile, import your CV (PDF, DOCX or TXT) or paste it, and check
   the extracted text. Or tap **Try one question now** at onboarding to
   rehearse "Tell me about yourself" straight away.
3. Add a job description.
4. Practice setup → choose a mode → Start. The first voice session downloads
   the speech model (see below).

No AI key is in the app. The app registers a random install ID with the
backend and the backend calls the model provider.

**Free and Premium.** Free users get a few minutes of practice a day (5 by
default, counted only while a practice screen is open). Premium (monthly,
yearly, or a 30-day interview sprint; Google Play or the App Store) removes
the limit, and coaches and universities can hand out access codes
(`docs/coach-university-channel.md`). See `docs/play-billing-setup.md`.

**Grounded by default.** Model answers and rewrites use only facts from your
CV and notes. The opt-in *creative examples* mode (on the practice setup
screen) lets the AI invent plausible examples for practice.

## Modes

**Mode 1: answer, then coach.** A detected question triggers a chime and a
"Your turn" cue. Your answer is recorded until silence (default 3 s), then
transcribed. The LLM coaches it against your CV, the job description and STAR,
using on-device measurements (word count, words per minute, filler words).
The feedback streams in and is shown as:

- an overall score and four scores (structure, specificity, relevance,
  delivery), each with a one-line reason,
- quotes of your own words, with what each did for the answer. A quote is
  only shown if it really appears in what you said,
- what from your CV you could have used,
- a rewrite of your weakest part, which you can copy. In the default
  grounded mode, figures in the rewrite that are not in your CV or your
  answer are flagged,
- the one thing to change next, and how you differ from your last attempt.

Retry the same question as often as you like; every attempt is stored with
its scores, the retry prompt includes your previous attempt, and the attempts
card shows how the scores moved. If the model ignores the format the feedback
is shown as plain text. The format is read by `lib/llm/coach_feedback.dart`.

**Mode 2: model answer.** The app listens for the interviewer's question and
streams a model answer tailored to your CV and the job. Read it, then tap
**Next question** when you are done; the app goes back to listening. You do
not answer out loud in this mode. While an answer is on screen you can:

- refine it: *Different example*, *Shorter*, *More technical* or
  *More specific* (each regenerates the answer),
- save it to your saved answers,
- hide or show it.

At the end of the session a review lists every question with its model answer.

Both modes share one listening pipeline; only the prompts and UI flow differ.
If voice is unavailable (no mic permission, unsupported CPU) the session
continues with typed questions and answers.

## Speech engine and the model download

| Stage | Implementation |
|-------|----------------|
| Capture | `record` package, 16 kHz mono PCM16, converted to float32 in memory |
| Speech detection | On-device voice activity detection with an adaptive noise floor (`lib/vad`) |
| Transcription | sherpa-onnx streaming zipformer (English), words appear as they are spoken |
| Question detection | Rules (`lib/detection`); a line the rules miss can be checked once by the LLM (Mode 1/2 fallback, text only) |

Each stage sits behind an interface (`AudioSource`, `Vad`, `SpeechRecognizer`,
`QuestionDetector`, `LlmClient`) and can be swapped.

**Models** are downloaded on first use from Hugging Face at pinned revisions
and verified against SHA-256 digests; a mismatch is never installed. Manage
them in Settings.

| Model | Size | Notes |
|-------|------|-------|
| Fast (default, 20M zipformer) | about 44 MB | lowest latency |
| Accurate (zipformer) | about 74 MB | better with accents and uncommon words |

Model files are not committed to this repository.

## Privacy

| What | Where it goes |
|------|---------------|
| Microphone audio | Processed in memory on the phone, then discarded. Never uploaded. **Never written to disk** (there is no audio column in the database, and a test asserts it). |
| Speech engine | sherpa-onnx, on-device. No cloud speech or transcription service is used. |
| Documents, job descriptions, transcripts, answers, feedback | Text in a local SQLite database (drift). |
| Text sent to the LLM | Your name and target role, CV/notes (or the most relevant excerpts if long), the job description, each question, and your transcribed answer when you ask for feedback. Text only, over HTTPS. |
| Install ID | A random ID in secure storage (Android Keystore backed), used for the daily free time. No account, name or email. |

**AI providers.** The backend sends prompts to Google Gemini, with Groq as a
backup. It does not store or log prompt text; it logs only counts, the model
used and timings (`docs/backend-monitoring.md`). Use a **paid (billing
enabled) Gemini API key** for the backend: under Google's terms, prompts sent
on the unpaid tier may be used to improve Google's products, and your CV is in
every prompt. Check both providers' current data terms before release.

**Deleting data.** Delete one session from History, a profile and all its data
from the profile screen (one action, enforced by cascading foreign keys and
tested), or everything from Settings → Delete all data.

The same disclosure is in the app (Settings → Privacy details).

## AI usage

- Mode 1 uses 1 LLM call per answer (the coach uses the stronger "quality"
  model tier); Mode 2 uses 1 per question, plus 1 for each refinement. A
  per-session question cap (default 10, up to 30) is enforced.
- **Cached prefix.** CV, job description and rules go in a prefix that is
  byte-identical for the whole session, so providers' prompt caching can
  reuse it.
- **Context budget** (about 3,000 tokens): if documents are too long, sections
  are ranked by keyword overlap with the job description (the CV header is
  always kept) and the rest are dropped.
- **Question types.** Each question is classified (small talk, introduction,
  setback, growth, fit, behavioural, technical, direct) and the prompts adapt
  the strategy and length to it.
- **Languages.** Answers and coaching can be in Spanish, Portuguese, French or
  Hindi (Settings → Practice language); speech recognition is English only, so
  other languages are typed.

## Architecture

```
AudioSource → UtteranceSegmenter(Vad) → Transcriber → TurnAssigner → QuestionDetector → PromptBuilder → LlmClient
 lib/audio      lib/vad               lib/transcription  lib/session   lib/detection      lib/llm
```

- `lib/session/session_engine.dart`: the Mode 1/2 state machine (plain Dart,
  fully injectable, no Flutter imports).
- State management: Riverpod. Provider overrides make it easy to swap in the
  mocked LLM and the fixture audio source in tests.
- Storage: drift (SQLite). Navigation: go_router.

## Known limitations

- **Turn-taking is time-based; there is no speaker diarization.** After a
  question is detected, speech that starts after the chime is assigned to you
  until silence. Pause the interview video while you answer, or the
  interviewer's voice will be treated as your answer. (Speaker diarization is
  out of scope for now.)
- Question detection is rule-based and will miss unusual phrasing; use "That's a
  question" or the per-line help button.
- Speech recognition is English only; other practice languages are typed.
- Speech detection is energy-based and can mistake other loud sounds for
  speech; practise in a quiet room.
- Answers shorter than five words are not coached automatically; edit the
  transcript ("Edit answer") if recognition cut it short.
- Scanned (image-only) PDFs have no extractable text; paste the text instead.
- iOS builds are set up (`docs/ios-codemagic-setup.md`) but less tested than
  Android.

## Tests

`flutter test` runs 520+ tests with no network, microphone or model files
(unit tests in `test/unit/`, widget, accessibility and small-screen tests in
`test/widget/`). The LLM and the backend are always faked
(`test/support/`). The backend has its own tests: `cd backend && npx vitest run`.

Use Settings → "Test transcription" to run a WAV file through the real
speech path on a device.

## Answer evaluation set

`tool/eval/dataset.dart` holds 200 interview questions in 11 categories
(intro, motivation, behavioral, setback, leadership, situational, role
knowledge, culture, logistics, curveballs, small talk) and 6 fictional
candidates with rich, thin and empty CVs. `tool/eval_answers.dart` runs them
through the backend and scores each answer (length, CV specifics, invented
figures, buzzwords, filler openings).

```sh
cd backend && npx wrangler dev                       # in one terminal
dart run tool/eval_answers.dart                      # 12 questions per candidate
dart run tool/eval_answers.dart --full               # all 200 for every candidate
dart run tool/eval_answers.dart --candidate=nocv --category=setback
dart run tool/eval_answers.dart --creative           # the opt-in invention mode
```

`tool/eval_feedback.dart` does the same for the Mode 1 coach, on eight sample
answers of known quality (`tool/eval/feedback_cases.dart`). It reports whether
the format was followed, whether every quote is real, whether the rewrite stays
inside the candidate's facts, and whether strong answers score at least 2
points above weak ones. It takes the same `--baseline` and `--tolerance`
options.

Add `--judge` to `eval_answers.dart` to have a model rate every answer for
relevance and naturalness (1-5 each) as well.

Run both before changing a prompt or switching models. Save a summary as a
baseline, then compare: `--out=build/eval/baseline.json` first, and later
`--baseline=build/eval/baseline.json` exits with code 1 if any rate drops by
more than `--tolerance` points (default 5). The dataset itself is checked by
`test/unit/eval_dataset_test.dart` and needs no network.

## Project layout

```
lib/
  app/            router, theme
  audio/          capture, WAV/PCM utils, turn chime
  vad/            voice activity detection, utterance segmenter
  transcription/  sherpa-onnx recognizer, model store, transcript formatter
  detection/      rule-based question detector
  session/        pipeline, turn assignment, session engine, LLM runner
  llm/            backend client, prompt builder, question types, languages
  billing/        store purchases, entitlement, practice-time meter
  progress/       practice score, streak, weakest skill
  questions/      role question packs
  eval/           answer and feedback scorers, LLM judge (used by tool/)
  documents/      PDF / DOCX / TXT text extraction
  storage/        drift database, settings, secure storage
  telemetry/      anonymous events (labels and counts only)
  features/       screens (UI only)
backend/          Cloudflare Worker: auth, AI proxy, free time, purchases
docs/             plan, billing, monitoring, analytics, channel guides
```
