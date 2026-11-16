// Public Terms and Privacy pages, linked from the paywall. Google Play
// requires subscription apps to publish them. These are plain templates that
// describe how the app works; have them reviewed before launch.

const page = (title: string, body: string) =>
  `<!doctype html><html lang="en"><head><meta charset="utf-8">` +
  `<meta name="viewport" content="width=device-width,initial-scale=1">` +
  `<title>${title} - AI Interview</title>` +
  `<style>body{font:16px/1.55 system-ui,sans-serif;max-width:42rem;margin:2rem auto;padding:0 1rem;color:#14312f}` +
  `h1{font-size:1.6rem}h2{font-size:1.1rem;margin-top:1.6rem}a{color:#0f766e}</style>` +
  `</head><body><h1>${title}</h1>${body}</body></html>`;

function contact(email?: string): string {
  return email
    ? `<h2>Contact</h2><p>Questions: <a href="mailto:${email}">${email}</a>.</p>`
    : '';
}

export function legalPage(kind: 'terms' | 'privacy', email?: string): string {
  if (kind === 'terms') {
    return page(
      'Terms of Use',
      `<p>AI Interview is a rehearsal tool for practising interviews. Do not use
it during a real interview. Answers are AI-written drafts: check them, and do not
state anything in a real interview that is not true for you.</p>
<h2>Free use</h2><p>Free use includes 5 minutes of practice per day, counted while a
practice screen is open. The allowance resets at midnight in your time zone.</p>
<h2>Premium subscription</h2><p>Premium removes the daily limit. It is sold monthly or
yearly through Google Play (Android) or the App Store (iPhone), at the price shown in the
app. Payment is charged to your Google Play or Apple ID account. The subscription renews automatically until you cancel it at
least 24 hours before the end of the current period.</p>
<h2>Cancelling and refunds</h2><p>Manage or cancel in Google Play (Menu, Payments and
subscriptions, Subscriptions) or on an iPhone in Settings, your name, Subscriptions. Cancelling stops the next renewal; you keep Premium until
the end of the period you paid for. Refunds are handled by Google Play or Apple under their policies.</p>
<h2>Changes</h2><p>We may change these terms or the free allowance; continuing to use the
app means you accept the update.</p>${contact(email)}`,
    );
  }
  return page(
    'Privacy Policy',
    `<p>Microphone audio is turned into text on your phone and is never uploaded or
saved. Only text is sent to our service so it can write answers: your name, target role,
CV and notes, the job description, each question, and your transcribed answer when you ask
for feedback. The service forwards that text to a hosted AI model provider and does not
store or log it.</p>
<h2>What we keep</h2><p>A random install ID (no account, name or email), how many seconds
of free practice you used today, and, if you subscribe, your Google Play purchase token or App Store transaction id and
when your subscription ends. Your documents, transcripts and history stay in a database on
your phone.</p>
<h2>Crash reports and statistics</h2><p>Release builds send anonymous crash reports and a
few usage counts (for example which practice mode was started) to Google Firebase
(Crashlytics and Analytics). They contain the device model, Android version and app version,
never your CV, questions, answers or voice. The advertising ID is not collected. You can turn
them off in Settings.</p>
<h2>Payments</h2><p>Payments are processed by Google Play or the App Store. We never see your card details.</p>
<h2>Deleting data</h2><p>Delete everything on your phone from Settings. Uninstalling the
app removes it.</p>${contact(email)}`,
  );
}
