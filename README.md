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

Platform: **Android** first (minSdk 24). iOS is planned but not set up.

## Quick start

Requirements: Flutter 3.47+ (stable), Dart 3.13+, Android SDK with NDK and
CMake (the whisper.cpp bindings compile native code).

```sh
flutter pub get
dart run build_runner build   # regenerates lib/storage/database.g.dart
flutter analyze
flutter test
flutter run                   # on an arm64 Android phone
```

1. Create a free key at <https://console.groq.com/keys> and paste it at
   onboarding. The app checks it against Groq's `/models` endpoint (no chat
   quota is used) and stores it in `flutter_secure_storage`.
2. Create a profile, import your CV (PDF, DOCX or TXT) or paste it, and check
   the extracted text.
3. Add a job description.
4. Practice setup → choose a mode → Start. The first voice session downloads
   the speech model (see below).

No API key is bundled with the app. Without your own key it cannot call any
LLM.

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
| VAD | Energy-based with adaptive noise floor (default) or Silero (ggml, via whisper.cpp) |
| Transcription | whisper.cpp through `whisper_cpp_flutter_plus`, English models |
| Question detection | Rules only (`lib/detection`), no LLM |

Each stage sits behind an interface (`AudioSource`, `Vad`, `Transcriber`,
`QuestionDetector`, `LlmClient`) and can be swapped.

**Models** are downloaded on first use from Hugging Face and verified against
pinned SHA-256 digests; a mismatch is never installed. Downloads resume if
interrupted. Manage them in Settings.

| Model | Size | Notes |
|-------|------|-------|
| `ggml-base.en` (default) | about 141 MB | more accurate |
| `ggml-tiny.en` | about 74 MB | faster |
| `ggml-silero-v6.2.0` (optional VAD) | under 1 MB | better at ignoring noise |

Model files are not committed to this repository.

### Why `whisper_cpp_flutter_plus`

Compared with `whisper_ggml` and a custom `dart:ffi` build:

- It accepts **in-memory float32 PCM**, which is exactly what our VAD produces,
  so audio never touches disk. `whisper_ggml` needs a temporary WAV per
  utterance for batch transcription.
- It ships a checksum-pinned model catalog and a resumable downloader, and a
  Silero VAD.
- Risk: single maintainer and low adoption (about 2k downloads/month at the
  time of writing; MIT; last release October 2026). That is why it is only used
  behind the `Transcriber` interface. `whisper_ggml` (more widely used, newer
  whisper.cpp) is the fallback. The package ships **arm64-v8a and armeabi-v7a
  only**, so on an x86 emulator the app falls back to typed practice.

## Privacy

| What | Where it goes |
|------|---------------|
| Microphone audio | Processed in memory on the phone, then discarded. Never uploaded. **Never written to disk** (there is no audio column in the database, and a test asserts it). |
| Speech engine | whisper.cpp, on-device. No cloud speech or transcription service is used. |
| Documents, job descriptions, transcripts, answers, feedback | Text in a local SQLite database (drift). |
| Text sent to the LLM | Your name and target role, CV/notes (or the most relevant excerpts if long), the job description, each question, and your transcribed answer when you ask for feedback. Text only, over HTTPS. |
| API key | Secure storage (Android Keystore backed). |

**LLM provider (Groq).** Groq states that it does not retain inference
inputs/outputs by default, may keep logs for up to 30 days for abuse
monitoring, and offers an opt-out in its Data Controls. Source:
<https://console.groq.com/docs/your-data> (checked 2026-11-11). We chose Groq
over Gemini's free tier because Gemini's free tier may use inputs to improve
Google's products, and your CV is included in every prompt.

**Deleting data.** Delete one session from History, a profile and all its data
from the profile screen (one action, enforced by cascading foreign keys and
tested), or everything including the API key from Settings → Delete all data.

The same disclosure is in the app (Settings → Privacy details).

## LLM usage and free-tier limits

- Default model `openai/gpt-oss-120b`, falling back once to
  `openai/gpt-oss-20b` on a rate limit (its own limit bucket).
- Groq's free tier at the time of writing: about 30 requests/minute, 1,000
  requests/day, 8,000 tokens/minute, 200,000 tokens/day per model. Check
  <https://console.groq.com/docs/rate-limits> for your current limits.
- Mode 1 uses 1 LLM call per answer; Mode 2 uses 1 per question, plus 1 for each refinement. The live
  screen shows `Q used/cap · LLM calls`, and a per-session question cap
  (default 10, up to 30) is enforced.
- **Cached prefix.** CV, job description and rules go in a system message that
  is byte-identical for the whole session, so Groq's automatic prompt caching
  can reuse it (cached tokens do not count toward rate limits).
- **Context budget** (about 3,000 tokens): if documents are too long, sections
  are ranked by keyword overlap with the job description (the CV header is
  always kept) and the rest are dropped. Selection depends only on the job
  description, so the prefix stays stable. Embeddings are left for later.
- Output is capped per request, and reasoning output is disabled
  (`include_reasoning: false`).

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
- Question detection is rule-based and will miss unusual phrasing; use "Treat
  as question" or the per-line help button.
- English only (`.en` models).
- The energy VAD cannot tell speech from other loud sounds; try Silero in
  noisy rooms.
- Whisper can hallucinate on noise; common stock phrases are filtered, but not
  all.
- Each question must be answered by voice or typing; there is no
  multi-question queue.
- Scanned (image-only) PDFs have no extractable text; paste the text instead.
- Not set up or tested on iOS.

## Tests

`flutter test` runs 160+ tests with no network, microphone or model files:

- `test/unit/`: question detector, prompt builder, context budget, turn
  assignment, VAD segmentation, SSE parsing, the HTTP client (mocked), text
  extraction, speech metrics, database cascades, and the session engine
  end-to-end (synthetic audio → VAD → scripted transcriber → detector →
  mocked LLM → feedback → database).
- `test/widget/`: live session screen in every phase, onboarding, privacy.
- The LLM is always mocked (`test/support/fakes.dart`), so no API calls run in
  CI.
- `test/fixtures/audio/`: real WAV fixtures for whisper tests would go here;
  see `SOURCES.md` for the provenance and license requirements. **None are
  committed yet**: transcription accuracy has not been tested against real
  speech in CI. Use Settings → "Test transcription with a WAV file" to run any
  16-bit PCM WAV through the real VAD + whisper + detector path on a device.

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
  vad/            energy + Silero VAD, utterance segmenter
  transcription/  whisper adapter, model store, transcript cleaner
  detection/      rule-based question detector
  session/        pipeline, turn assignment, session engine, metrics
  llm/            client, SSE parser, prompt builder, context budget
  documents/      PDF / DOCX / TXT text extraction
  storage/        drift database, settings, secure key store
  features/       screens (UI only)
```
