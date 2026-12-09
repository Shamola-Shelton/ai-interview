# Google Play billing setup

The app and the Worker are built. These are the steps only you can do in
Google's consoles. Until they are done, the paywall shows "Subscriptions are
not available on this device", and nothing can be bought.

Billing needs three things: an app uploaded to Google Play, two subscription
products, and a service account the Worker uses to check purchases.

## 1. Release signing and the first upload

Release builds are signed with the debug key, which Google Play rejects.

1. Create a keystore (keep the file and both passwords somewhere safe; losing
   them means you cannot update the app):

   ```sh
   keytool -genkey -v -keystore upload-keystore.jks -alias upload -keyalg RSA -keysize 2048 -validity 10000
   ```

2. Create `android/key.properties` (it must not be committed):

   ```
   storePassword=...
   keyPassword=...
   keyAlias=upload
   storeFile=C:/path/to/upload-keystore.jks
   ```

3. That is all: `android/app/build.gradle.kts` already uses `key.properties` when it exists.
4. Build the bundle Google wants:

   ```sh
   flutter build appbundle --release --dart-define=BACKEND_URL=https://ai-interview-api.shamolashelton.workers.dev
   ```

5. In Play Console create the app (package name `com.shelnova.aiinterview`,
   which cannot change later) and upload the `.aab` to **Internal testing**.
   Add yourself and anyone testing under **License testing**.

## 2. The subscriptions

Play Console > your app > **Monetize with Play > Products > Subscriptions**.

| Product ID | Base plan | Billing period | Price |
|---|---|---|---|
| `premium_monthly` | `monthly` | every 1 month, auto-renewing | USD 6.99 |
| `premium_yearly` | `yearly` | every 1 year, auto-renewing | your choice (see below) |
| `premium_sprint` (optional) | `sprint` | **prepaid**, 1 month, no renewal | e.g. USD 14.99 |

- Use exactly these product ids; the app and the Worker look for them.
- **Interview sprint** (optional): a subscription whose only base plan is
  *Prepaid* for 1 month. It is paid once and does not renew; the paywall
  shows it as "Interview sprint, paid once, does not renew" when it exists.
  Leave it out and the paywall simply does not show it.
- **Free trial** (optional): add an offer to the yearly (or monthly) base
  plan with a free phase, e.g. 7 days, eligibility "New customers". The
  paywall then says "Start 7-day free trial" and "7 days free, then
  <price>". Google only offers it to people who have not had it before.
- **Yearly price:** the app shows whatever you set and works out the saving
  itself. USD 59.99 (about 28% off) is a reasonable start; USD 69.99 is about
  17% off.
- Activate both base plans.

## 3. Let the Worker check purchases

1. Google Cloud console: create (or pick) a project, enable the
   **Google Play Android Developer API**, then create a **service account**
   and a **JSON key** for it.
2. Play Console > **Users and permissions** (or Setup > API access): invite the
   service account's email and give it **View financial data** and **Manage
   orders and subscriptions** for this app.
3. Give the key to the Worker as a secret (paste the whole JSON file):

   ```sh
   cd backend
   npx wrangler secret put GOOGLE_PLAY_SERVICE_ACCOUNT_JSON
   ```

   Optionally set a contact address shown on the Terms and Privacy pages:

   ```sh
   npx wrangler secret put SUPPORT_EMAIL
   ```

Google can take a few hours to start accepting a new service account.

## 4. Turn the daily limit on

The Worker deployed with `ENFORCE_USAGE` set to `"false"`, so the old app
keeps working. Once the new app is installed:

1. In `backend/wrangler.jsonc` change `"ENFORCE_USAGE"` to `"true"`.
2. `cd backend && npm test && npx wrangler deploy`

From then on free users get 5 minutes a day (`FREE_DAILY_SECONDS`), counted
while a practice screen is open, and AI answers need free time or Premium.

## 5. Test a purchase

Install the app from the internal testing link (not a sideloaded APK) on a
phone signed in to a license-tester Google account, then:

- Buy monthly and yearly. Premium should unlock at once and the home screen
  should say Premium.
- Reinstall, open the paywall, tap **Restore purchases**.
- Cancel in Google Play. Premium continues to the end of the paid period.
- Use up the free time on a second install: the paywall should open at zero.

Test purchases renew every few minutes, so you can watch renewals and
expiry quickly.

## What the Worker does with a purchase

- `POST /v1/purchase/verify` asks Google Play whether the token is a real,
  active subscription for this app and one of the two product ids, then stores
  when it ends and acknowledges it (Google refunds unacknowledged purchases
  after three days).
- A subscription follows the Google account to a new install through
  Restore, but only one install at a time: the newest claim wins.
- Near the end of each period the Worker re-checks Google, so renewals extend
  Premium and refunds or lapsed payments end it. A Google outage never takes
  Premium away.
