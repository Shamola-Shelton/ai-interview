# App Store submission checklist

Checked against Apple's App Review Guidelines (December 2026). Work through
it top to bottom. Part 1 is already done in the repository; parts 2 to 5 need
you in App Store Connect, Codemagic or on a real iPhone.

## 1. Done in the repository

| Requirement | Guideline | Where |
|---|---|---|
| Explicit permission before personal data goes to a third-party AI, naming the providers | 5.1.1(i), 5.1.2(i) | Onboarding checkbox, a prompt for existing users, and a Settings switch to withdraw (`lib/features/common/ai_consent.dart`). Nothing is sent until agreed: every practice start goes through it. |
| Privacy policy link in the app and reachable on the web | 5.1.1(i) | Paywall and Settings > Privacy details; page at `/legal/privacy` (`backend/src/legal.ts`), rewritten for iPhone, AI providers, consent, retention, deletion, children |
| Terms of Use (EULA) link | 3.1.2 | Paywall; page at `/legal/terms` |
| Subscription terms on the paywall: price, period, auto-renewal, cancel steps, restore | 3.1.2 | `lib/features/paywall/paywall_screen.dart`, `lib/billing/store_info.dart` |
| No unlocking of features with codes on iPhone | 3.1.1 | The access-code entry is hidden on iOS. Use App Store offer codes instead (part 3). |
| No mention of other platforms on iPhone | 2.3.10 | Store names come from `storeInfo`; privacy text says "operating system" |
| Privacy manifest | Required since May 2024 | `ios/Runner/PrivacyInfo.xcprivacy`, added to the Xcode project |
| Microphone purpose string, written for the user | 5.1.1 | `NSMicrophoneUsageDescription` in `Info.plist` |
| Export compliance (HTTPS only) | Upload | `ITSAppUsesNonExemptEncryption` is false |
| No account, so no sign-in and no account deletion | 5.1.1(v) | Delete all data in Settings |
| Tracking: none, no ad ID | ATT | Firebase ad ID collection off; `NSPrivacyTracking` false, so no ATT prompt |
| App icon 1024 px with no transparency | Upload | Checked |
| iPhone screenshots at 6.9 inch (1320 x 2868), flattened | Upload | `assets/store/ios_6.9in/` (sample data) |
| Rehearsal-only notice | 1.1 | Shown at onboarding, on every screen, in the privacy text |

## 2. Before you submit (you do these)

1. **Test on a real iPhone through TestFlight first.** The iOS app has never
   been built or run: the first Codemagic run is the first time. Check, on a
   physical phone: it launches, the microphone prompt appears, the speech
   model downloads and transcribes (sherpa-onnx on iOS is the biggest
   unknown), a coach answer gets feedback, a sandbox purchase unlocks
   Premium, Restore purchases works, and Delete all data returns to the
   welcome tour. A crash on launch or a broken feature is the most common
   rejection (2.1).
2. **Set `SUPPORT_EMAIL`** on the Worker (`npx wrangler secret put
   SUPPORT_EMAIL`). The privacy page shows no contact address without it,
   and Apple needs a working contact and support URL.
3. **Deploy the backend** with this version (`cd backend && npx wrangler
   deploy`) so the new privacy and terms pages are live, and keep it running
   while Apple reviews. If it is down the reviewer sees errors.
4. **Create the subscriptions** in App Store Connect (see
   `docs/ios-codemagic-setup.md`): `premium_monthly` and `premium_yearly` in
   one subscription group, with localized names, prices and a review
   screenshot of the paywall (`assets/store/ios_6.9in/5_premium.png`).
   The first time, attach them to the app version you submit.
5. **Accept the Paid Apps Agreement** and add bank and tax details.
6. Put the same Worker secrets in place that Apple verification needs (see
   `docs/ios-codemagic-setup.md`), and check a sandbox purchase verifies.

## 3. App Store Connect fields

- **Privacy Policy URL:** `https://ai-interview-api.shamolashelton.workers.dev/legal/privacy`
- **Support URL:** a page or email link people can reach (a simple page on
  your own site is best).
- **Terms of Use (EULA):** either Apple's standard EULA or a custom one with
  `https://ai-interview-api.shamolashelton.workers.dev/legal/terms`. Also put
  the Terms link at the end of the App Description.
- **Category:** Education (or Productivity).
- **Age rating:** answer the questionnaire honestly. The app produces text
  with a generative AI model, so say so where it asks about AI-generated
  content. It has no user-to-user content, no web browsing and no mature
  content.
- **Screenshots:** upload `assets/store/ios_6.9in/` under iPhone 6.9 inch. They
  use sample data. The same set may be used for the 6.5 inch size if asked.
- **Offer codes (optional):** to give a coach's students free Premium on
  iPhone, use App Store Connect > Subscriptions > Offer Codes. Do not use
  the in-app access codes on iPhone.
- **Version release, "What's new", promotional text, keywords:** write your
  own; do not mention Android or Google Play.

## 4. App Privacy ("nutrition label") answers

Collected, and **not** used for tracking:

| Data type | Linked to the user | Purpose |
|---|---|---|
| Other user content (CV, job description, questions, answers) | No | App functionality |
| User ID (the random install ID) | Yes | App functionality |
| Purchases (App Store transaction id) | Yes | App functionality |
| Crash data and performance data | No | App functionality |
| Product interaction (which features are used) | No | Analytics |
| Device ID (Firebase app instance id) | No | Analytics, app functionality |

"Data used to track you": none. Not collected: contact info, location,
health, financial info, browsing history, search history, audio, contacts,
photos, advertising data. Audio never leaves the phone.

Check these against Firebase's current Apple privacy disclosure
(firebase.google.com/docs/ios/app-store-data-collection) when you submit,
and keep `ios/Runner/PrivacyInfo.xcprivacy` in step with what you declare.

## 5. Notes for App Review (paste into "Notes")

> AI Interview is a rehearsal app for practising job interviews with recorded
> or mock interviews. It is not for use during real interviews and says so
> throughout.
>
> No sign-in is needed. To try it: finish the welcome tour (tick both boxes;
> the second is the user's agreement to send their text to our AI service),
> then tap "Try one question now". Type an answer to get coaching. Practice
> can also be done by typing, without the microphone.
>
> The microphone is used only to hear interview questions played near the
> phone. Speech is turned into text on the device; audio is never uploaded or
> stored. A small speech model (about 44 MB) downloads on first use.
>
> Free users get 5 minutes of practice a day. Premium is a monthly or yearly
> auto-renewing subscription (Settings or the paywall: Restore purchases is
> on the paywall). Text the user chooses to send is processed by hosted AI
> models (Google Gemini, with Groq as a backup) after the user agrees.

## 6. Known risks, in order

1. **iOS has not been run.** Everything above assumes it launches and the
   speech model works on iPhone. Test before submitting.
2. **Subscriptions in review.** Missing metadata, a missing paywall
   screenshot or products not attached to the version are common causes of
   a rejection at this step.
3. **Paywall prominence.** Apple wants the billed price to be the most
   prominent thing; with a free trial, the trial text must not outweigh the
   price. The current paywall shows the price larger than the trial note.
4. **AI disclosure.** If the reviewer reaches the AI without seeing the
   consent, it would be a 5.1.2(i) problem. The tour blocks "Get started"
   until the box is ticked, and existing users are asked on the first
   practice.
5. **Backend availability** during review.
