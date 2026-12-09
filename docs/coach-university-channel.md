# Coach and university channel: access codes

Career coaches, bootcamps and university careers offices can buy Premium for
their students in bulk. They get an **access code**; each student enters it
in the app (Settings > Have an access code?) and has Premium for the agreed
number of days. No store purchase and no student payment details are
involved.

## How a code works

- A code grants Premium for `days` days from the moment a student redeems it.
- At most `seats` installs can redeem it. An install that redeemed it can
  enter it again without using another seat (for example after a reinstall
  that kept the same device registration).
- A code can have a last day it can be redeemed (`expires`, `YYYY-MM-DD`,
  UTC). Students who redeemed before that keep their days.
- Redeeming never shortens Premium someone already has (for example a
  yearly subscriber).
- Each install can try at most 10 codes a day, so codes cannot be guessed.
- Codes are matched without regard to case or spaces: `uni-spring27` and
  `UNI-SPRING27` are the same code.

## Issuing codes

Codes are kept in the Worker secret `ACCESS_CODES`, as JSON:

```json
{
  "UNI-SPRING27": { "days": 120, "seats": 300, "expires": "2027-06-30", "org": "uni-x" },
  "COACH-ANNA-01": { "days": 30, "seats": 10, "org": "coach-anna" }
}
```

```sh
cd backend
npx wrangler secret put ACCESS_CODES   # paste the whole JSON
```

To add a code, put the whole JSON again with the new entry. To stop a code,
remove it: students who already redeemed it keep Premium until their days
run out. `days` must be 1 to 730 and `seats` at least 1; entries that break
these rules are ignored.

Pick codes that are hard to guess (at least 8 characters with a random
part, such as `UNI-X-7QK4M2`).

## Seeing who uses them

- The Worker log line `access code redeemed: org=<org> seat=joined|already`
  shows each redemption, with the `org` label and never the student.
- Analytics: the `code_redeemed` event counts redemptions in the app.
- Seat use per code is stored in the `TOKEN_OWNER` Durable Object named
  `code:<CODE>`.

## Selling codes (suggested)

- Price per seat below the consumer price (for example 40-60% of the
  monthly price for a 90-day seat), with a minimum of 10 seats.
- Offer a free pilot code (10 seats, 14 days) to a careers office before
  a semester's interview season.
- The rehearsal-only stance matters here: the app is for practice before an
  interview, never for use during one, which is what institutions need to
  hear.
