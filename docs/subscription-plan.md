# Premium subscription plan

Status: **built and tested (Worker deployed with the limit off; app built). Waiting on the Google Play setup in docs/play-billing-setup.md, and on installing the new app before the limit is switched on.**

## Goal

- **Premium:** USD 6.99 per month, billed by Google Play.
- **Free:** 5 minutes of practice per day.

## What "5 minutes" means (needs your decision)

Recommended: **time the practice session screen is open and the app is in
the foreground**. It pauses when the app goes to the background or the screen
turns off, and it resets at the user's local midnight. That is roughly 3 to 5
model answers in Mode 2, or 2 coached answers in Mode 1.

Alternatives: count only the time the mic is listening and the user is
answering (fairer but harder to explain), or count AI answers instead of
minutes (simplest to enforce, but not what you asked for).

## How it works

The cap has to be enforced on the server. A cap that lives only in the app
can be bypassed by editing the app.

**Worker (the authority):**

- A new Durable Object per install tracks seconds used today and
  `premiumUntil`.
- `POST /v1/session/start` returns `{premium, secondsLeft, sessionToken}`. The
  token is signed and short-lived.
- `POST /v1/session/beat` is sent every 15 seconds while a session runs. It
  deducts time and returns what is left.
- `POST /v1/chat` needs a live session token. When the free time is used up it
  answers `402 paywall`, so the AI stops answering.
- `GET /v1/entitlement` refreshes the premium state from RevenueCat (cached for
  a few minutes).
- `POST /v1/rc/webhook` (checked with a shared secret) updates `premiumUntil`
  on purchase, renewal, cancellation, expiry and refund.
- The existing safety limits stay for everyone, premium included (150 calls a
  day, 20,000 overall).
- New secrets: `REVENUECAT_SECRET_KEY` and `RC_WEBHOOK_SECRET`.

**App:**

- `purchases_flutter` (RevenueCat SDK), with the anonymous install id as the
  app user id.
- A practice meter, a gate at session start and mid-session, a paywall screen
  and a Settings entry for the subscription.
- The free allowance shown in the welcome tour and on the home screen.

## What the user sees

- **Home:** a card "Free practice today: 3:40 left" with a Go Premium button.
- **During a session:** a small countdown in the top bar. A quiet banner at
  60 seconds left. At zero the answer being written is finished, the session
  pauses, and the paywall opens.
- **Paywall:** unlimited daily practice, the price as Google Play shows it
  ($6.99 per month), Subscribe, Restore purchases, Terms and Privacy links,
  "cancel any time in Google Play", and a Not now button.
- **Settings > Subscription:** status, renewal date, Manage (opens Google
  Play), Restore purchases.
- **Capped free users** can still open History, Saved answers, Profiles and
  Settings. Only practising is limited.

## Store and RevenueCat setup

1. **Google Play Console account** (one-time USD 25). Billing does not work
   without it.
2. **Final app id.** It is `com.shelnova.aiinterview` today. It can never
   change after the first upload, so decide now.
3. **Release keystore** and an app bundle (`.aab`). Release builds are still
   signed with the debug key. I can generate the keystore; you must back it up.
4. **Internal testing track** with you and any testers added as license
   testers. Sideloaded APKs cannot buy anything.
5. **Play product:** subscription `premium_monthly`, base plan `monthly`
   (every month), USD 6.99. Google converts other currencies.
6. **RevenueCat:** a new project (your account has Gist & Gain, Wash Rush,
   Ciudadano 128 and BibleWise, none for this app), a Play app using a Play
   service-account key you provide, the product, an entitlement `premium`, an
   offering `default` with a monthly package, and the webhook to the Worker. I
   can create these with the RevenueCat tools once you approve.
7. **iOS later** through the same RevenueCat project (App Store in-app
   purchase). Android first.

## Build order

1. **Worker metering and tests.** Free cap and session tokens, with a fake
   premium flag. No store needed.
2. **App meter, gating, paywall and settings**, tested against a fake
   entitlement.
3. **Store setup, RevenueCat and the SDK wiring.**
4. **Internal-testing build and purchase tests:** buy, renew, cancel, refund,
   restore, reinstall.
5. **Production release.**

Phases 1 and 2 can be built and tested before any store account exists.

## Risks

- **Reinstalling resets the free minutes**, because users are anonymous. The
  50-installs-per-IP-per-day limit slows mass abuse but not one person.
  Later fixes: Play Integrity checks or sign-in.
- **Premium follows the Google account, not the install.** A new phone needs
  Restore purchases.
- **Google's fee** is 15% on subscriptions, so about USD 5.94 per month before
  tax.
- **Play needs public Terms and Privacy pages** linked from the paywall. They
  can be hosted on the Worker or Cloudflare Pages.
- **5 minutes is tight**, so free users hit the paywall quickly. Good for
  conversion, but may feel harsh.

## Questions for you

1. What should count toward the 5 minutes? (Recommended: session screen open
   and in the foreground.)
2. Do you want to change the app id or app name before the first Play upload?
3. Should Premium include anything besides unlimited time?
4. Do you want a free trial? (Default: none.)
5. Do you already have a Google Play Console account?
