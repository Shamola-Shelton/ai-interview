# iOS and Codemagic setup

> Before you submit, work through `docs/app-store-submission.md`.

The iOS side of the project is prepared and `codemagic.yaml` is written. This
PC cannot build for iOS, so **the first Codemagic run is the first time the iOS
app is ever built**. Expect to fix a thing or two then.

What is already done in the project:

- Bundle id `com.shelnova.aiinterview`, display name "AI Interview", iOS 15 or
  later, iPhone only (no iPad screenshots needed).
- Microphone permission text, and the "no non-exempt encryption" flag, so App
  Store Connect does not ask about export compliance on every upload.
- App icon and launch screen generated; Firebase configured for iOS
  (`ios/Runner/GoogleService-Info.plist`), with crash reports and statistics off
  until the user's Settings choice is read.
- Subscriptions on iPhone: the app sends Apple's transaction id to the Worker,
  which checks it with the App Store Server API (the same idea as Google Play).
  Restore purchases, the renewal terms, and the Terms and Privacy links are on
  the paywall as Apple requires.

## 1. Put the project in a Git repository

Codemagic builds from a repository. The folder has none yet (and no commits).

```sh
git add -A
git commit -m "AI Interview"
git remote add origin <your GitHub, GitLab or Bitbucket URL>
git push -u origin main
```

`.env`, `backend/.dev.vars`, `android/key.properties` and keystores are already
ignored, so no secret is pushed.

## 2. Apple Developer account

1. Join the Apple Developer Program (USD 99 a year) and accept the agreements.
2. For subscriptions you must also accept the **Paid Apps Agreement** and add
   banking and tax details (App Store Connect > Business).

## 3. Create the app in App Store Connect

1. **Apps > New app**: platform iOS, bundle id `com.shelnova.aiinterview`
   (Codemagic can register it for you; if it is missing from the list, create
   it under Certificates, Identifiers & Profiles > Identifiers), SKU such as
   `aiinterview-ios`, name "AI Interview".
   App names are unique on the App Store. If "AI Interview" is taken, pick
   another (for example "AI Interview Coach"); the name on the phone can still
   be "AI Interview".
2. Open the app > **App Information** and copy the numeric **Apple ID**. Put it
   in `codemagic.yaml` as `APP_STORE_APPLE_ID`.

## 4. App Store Connect API key for Codemagic

1. App Store Connect > **Users and Access > Integrations > App Store Connect
   API > Team Keys**: generate a key with the **App Manager** role. Download the
   `.p8` (you can only do it once) and note the **Key ID** and **Issuer ID**.
2. Codemagic > **Teams > Integrations > Developer Portal > Connect**: add the
   Issuer ID, Key ID and the `.p8`. Name it `codemagic`, the name used in
   `codemagic.yaml` (change one or the other if you pick a different name).

Codemagic uses this key to sign the app automatically (it creates the
distribution certificate and provisioning profile) and to upload builds to
TestFlight. No certificates to export by hand.

## 5. Add the repository in Codemagic

Codemagic > **Add application**, choose the repository, and pick
**Use codemagic.yaml**. You will see two workflows:

- `checks`: analyzer and tests on every push (Linux, cheap).
- `ios-release`: runs when you push a tag that starts with `v`:

  ```sh
  git tag v1.0.0
  git push origin v1.0.0
  ```

  It analyzes, tests, signs, builds the IPA with the next TestFlight build
  number, uploads debug symbols to Firebase Crashlytics, and sends the build to
  TestFlight. Submitting to App Review is still a manual click.

You can also start `ios-release` by hand from the Codemagic page.

## 6. Subscriptions in App Store Connect

App > **Monetization > Subscriptions**:

1. Create a subscription group, for example "Premium".
2. Add two subscriptions, with exactly these product ids:

   | Product ID | Duration | Price |
   |---|---|---|
   | `premium_monthly` | 1 month | USD 6.99 |
   | `premium_yearly` | 1 year | your choice (USD 59.99 is about 28% off) |

3. Add a display name and description to each, a price, and a **review
   screenshot** of the paywall (take it from TestFlight).
4. No free trial or introductory offer.
5. Attach both to your first app version when you submit it. A first
   subscription is reviewed together with the app.

## 7. Let the Worker check App Store purchases

1. App Store Connect > **Users and Access > Integrations > In-App Purchase**:
   generate a key. Download the `.p8` and note its **Key ID**. The **Issuer ID**
   is the same as in step 4. (This is a different key from the one Codemagic
   uses.)
2. Give them to the Worker:

   ```sh
   cd backend
   npx wrangler secret put APPLE_ISSUER_ID
   npx wrangler secret put APPLE_KEY_ID
   npx wrangler secret put APPLE_PRIVATE_KEY   # paste the whole .p8 file
   ```

`APPLE_BUNDLE_ID` is already set in `backend/wrangler.jsonc`. Test purchases
made with a sandbox account are accepted: the Worker tries the production App
Store first and the sandbox second.

## 8. Test on a real iPhone

1. After a build finishes, open **TestFlight** in App Store Connect, add
   yourself as an internal tester and install from the TestFlight app.
2. App Store Connect > **Users and Access > Sandbox**: create a sandbox tester,
   and sign in with it under Settings > App Store > Sandbox Account on the
   iPhone. Sandbox subscriptions renew every few minutes.
3. Check, in this order: the welcome tour, the microphone prompt, a practice
   session (typed and by voice), the free-time countdown, the paywall prices,
   a purchase, **Restore purchases** after deleting and reinstalling, and a
   crash report arriving in Firebase Crashlytics.

## 9. Before you submit for review

- **Privacy policy URL:** `https://ai-interview-api.shamolashelton.workers.dev/legal/privacy`
- **Terms of Use:** the paywall links to `/legal/terms`. You can also put that
  address in the app description.
- **App Privacy ("nutrition label"):** answer to match the table in
  `docs/play-store-listing.md`: the CV, question and answer text is sent to
  your service to produce answers (not stored); crash logs and a few usage
  events go to Firebase; the install id and purchase history are linked to the
  user for app functionality; no tracking, and no advertising identifier.
- **Screenshots:** iPhone sizes are required (6.9-inch: 1320 x 2868, and
  6.5-inch: 1284 x 2778). Take them in an iPhone simulator, or from
  TestFlight on a real iPhone. Do not reuse the Android screenshots.
- **Age rating:** the app writes AI-generated text; answer the questionnaire
  accordingly.
- **Review notes:** say that the microphone is used only to hear practice
  questions and that speech is turned into text on the device.

## What was not tested

Nothing on iOS has been run. In particular: the first CocoaPods or Swift
Package resolution, the on-device speech engine on iPhone, the purchase flow
against a real or sandbox App Store, and the Crashlytics symbol upload. The
Worker's App Store checks are covered by automated tests against a faked App
Store only.
