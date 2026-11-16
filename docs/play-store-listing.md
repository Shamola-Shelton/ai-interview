# Google Play listing

Package: `com.shelnova.aiinterview`. Graphics are in `assets/store/`
(`python tool/make_store_assets.py` redraws them).

## Text

**App name:** AI Interview

**Short description (80 characters at most):**
Practise interviews out loud with an AI coach that knows your CV.

**Full description:**

> Walk into your next interview ready.
>
> AI Interview helps you rehearse. Play a mock or recorded interview near your
> phone, or type the questions, and practise answering out loud.
>
> Two ways to practise
> • Practice & get coached: answer each question in your own words, then get
>   scored feedback on content, structure and delivery, and try again.
> • See model answers: hear a question and get a strong, natural answer built
>   from your CV and the job you want, ready to practise saying.
>
> Built for rehearsal
> • Add your CV and the job description for answers that fit you and the role.
> • Refine an answer: a different example, shorter, more technical, more specific.
> • Save the answers you like.
> • Your voice is turned into text on your phone. Audio is never uploaded.
>
> Free and Premium
> Free practice includes 5 minutes a day. Premium (monthly or yearly) removes the
> limit. Cancel any time in Google Play.
>
> AI Interview is a rehearsal tool. Answers are AI-written drafts: check them,
> and do not use the app during a real interview.

**Category:** Education (or Productivity). **Contact email, privacy policy URL:**
`https://ai-interview-api.shamolashelton.workers.dev/legal/privacy`

## Graphics

| Asset | File | Size |
|---|---|---|
| App icon | `assets/store/icon_512.png` | 512 x 512 |
| Feature graphic | `assets/store/feature_graphic_1024x500.png` | 1024 x 500 |
| Phone screenshots | take from the phone, see below | at least 2, up to 8 |

Good screenshots to take (use a profile with a CV so the answers look real):

1. Home, with the two practice cards and the free-time card.
2. Model-answer session showing a question and an answer.
3. Coach session showing the scored feedback.
4. The setup screen (answer style).
5. The paywall with both plans.
6. The welcome tour's privacy step.

Capture with `adb exec-out screencap -p > shot.png` on an unlocked phone, or
the phone's own screenshot button.

## Data safety form (answer to match the app; check against your own review)

The app does the following, which is what the form should say:

| Data | Collected? | Why | Shared? |
|---|---|---|---|
| Voice and audio | No. Turned into text on the phone, never leaves it | | |
| CV, notes, job description, questions, answers (user content) | Yes, sent as text to our service and on to the AI model provider to write the answer. Not stored or logged by the service | App functionality | Yes, with the AI model provider (Groq) acting as a service provider |
| Crash logs, diagnostics | Yes (Firebase Crashlytics) | Analytics, app stability | Google Firebase |
| App interactions (a few anonymous events) | Yes (Firebase Analytics) | Analytics | Google Firebase |
| Device or other IDs | Yes: a random install ID, and the Firebase app instance ID. The advertising ID is not collected | Fraud prevention, security, analytics | No / Google Firebase |
| Purchase history | Yes: the Google Play purchase token, to check Premium | App functionality | Google Play |
| Name, email, phone, address, location, contacts, photos | No | | |

- Data is encrypted in transit (HTTPS).
- Users can turn crash reports and statistics off in Settings, and can delete
  everything on the phone in Settings > Delete all data. For data held by the
  service (the install ID and today's practice seconds), they can contact you.
- The microphone permission is used only to hear the practice questions.

## Other forms

- **Content rating:** no violence, sexual content or user-to-user contact. It
  uses generative AI to write text, so answer the AI-content questions
  honestly.
- **Target audience:** adults (job seekers). Not designed for children.
- **Ads:** none.
- **Subscriptions:** see `docs/play-billing-setup.md`.
