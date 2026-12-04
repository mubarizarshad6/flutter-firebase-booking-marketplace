<p align="center">
  <img src="docs/media/banner.png" alt="Handy, a booking marketplace for iOS, Android and web" width="100%">
</p>

<h1 align="center">Handy</h1>
<p align="center"><b>A two-sided booking marketplace in Flutter and Firebase</b></p>

<p align="center">
  <a href="https://github.com/mubarizarshad6/flutter-firebase-booking-marketplace/actions/workflows/ci.yml"><img alt="CI" src="https://github.com/mubarizarshad6/flutter-firebase-booking-marketplace/actions/workflows/ci.yml/badge.svg"></a>
  <img alt="Flutter 3.50" src="https://img.shields.io/badge/Flutter-3.50-02569B?logo=flutter&logoColor=white">
  <img alt="Firebase" src="https://img.shields.io/badge/Firebase-Firestore%20%2B%20Functions-FFCA28?logo=firebase&logoColor=black">
  <img alt="Stripe Connect" src="https://img.shields.io/badge/Stripe-Connect-635BFF?logo=stripe&logoColor=white">
  <a href="LICENSE"><img alt="MIT license" src="https://img.shields.io/badge/license-MIT-blue"></a>
</p>

Customers book local pros (cleaners, handymen, dog walkers), pay in the app and chat with them. Pros accept jobs, get paid out through **Stripe Connect** and see their earnings. One **Flutter** codebase for iOS, Android and web, on a **Firebase** backend: Firestore, Cloud Functions, Auth and Cloud Messaging.

It runs in **demo mode with zero setup**: a built-in backend applies the same rules as the Cloud Functions, so you can try both sides of a booking in a minute.

> This is a public sample project by Mubariz Arshad, written to show how I build marketplace apps with payments. It is not client work. All people, businesses and reviews in the demo are fictional.

## See it in action

<table>
  <tr>
    <td width="40%" align="center"><img src="docs/media/demo.gif" alt="Choosing a cleaner, a service and a time, then authorising a $240 hold and waiting for the pro to confirm" width="320"></td>
    <td>

**From search to a card hold**

1. Pick a pro, then a service. Prices and reviews are on the profile.
2. The slot board shows only times that are really free, in the pro's time zone.
3. The card is **held**, not charged. The cancellation terms are shown before booking.
4. The booking waits for the pro, who sees what they will earn after the 10% fee.

<sub>Recorded from the web build in demo mode, at real speed.</sub>

</td>
  </tr>
</table>

**Customer side**

<p align="center">
  <img src="docs/media/customer-screens.png" alt="Six customer screens: find a pro, choose a service, pick a time, hold the card, wait for the pro, and chat" width="100%">
</p>

**Pro side, and dark mode**

<p align="center">
  <img src="docs/media/pro-screens.png" alt="Six screens: the pro's new requests, earnings after fees, Stripe payouts, the customer's bookings, a review form, and dark mode" width="100%">
</p>

<details>
<summary>All twelve screens at full size</summary>
<br>
<p>
  <img src="docs/screenshots/discover.png" width="420" alt="Discover" />
  <img src="docs/screenshots/pro-profile.png" width="420" alt="Pro profile" />
  <img src="docs/screenshots/slot-board.png" width="420" alt="Slot board" />
  <img src="docs/screenshots/card-hold.png" width="420" alt="Card hold" />
  <img src="docs/screenshots/booking-requested.png" width="420" alt="Booking requested" />
  <img src="docs/screenshots/chat.png" width="420" alt="Chat" />
  <img src="docs/screenshots/pro-home.png" width="420" alt="Pro home" />
  <img src="docs/screenshots/pro-request.png" width="420" alt="Pro request" />
  <img src="docs/screenshots/pro-payouts.png" width="420" alt="Payouts" />
  <img src="docs/screenshots/bookings.png" width="420" alt="Bookings" />
  <img src="docs/screenshots/review.png" width="420" alt="Review" />
  <img src="docs/screenshots/discover-dark.png" width="420" alt="Dark mode" />
</p>
</details>

## What makes a marketplace hard, and how this handles it

1. **Double bookings.** Two customers tap the same time at the same moment. Every booking claims the 15-minute cells it covers inside a Firestore transaction, so overlapping requests cannot both succeed. A test fires two bookings at once and checks that exactly one wins.
2. **Duplicate charges.** A double tap, a retry on a weak connection, a function that runs twice. Each booking request carries an idempotency key. The server derives the booking id from it and passes Stripe its own idempotency keys, so a retry returns the same booking and the same PaymentIntent.
3. **Money in the wrong place.** The card is only **authorised** when the customer books (a hold). The money is **captured** when the pro completes the job, minus the platform fee, and Stripe transfers it to the pro's connected account. Declines and early cancellations release the hold. A late cancellation captures only the fee.
4. **Trusting the client.** No app build can write a price, a status, a rating or a Stripe flag. Every money or status action is a Cloud Function, and the security rules deny everything else. Tests cover this by acting as different users.
5. **Time zones.** Availability is defined in the pro's own zone and shown there, with the zone named. It is correct across daylight-saving changes and for 30- and 45-minute offsets. The app and the server use the same hand-worked test cases.

## Features

**Customers**
- Browse pros by category, with rating, starting price and next available time.
- Choose a service, then a time on the slot board: days with open-slot counts, then times grouped into morning, afternoon and evening.
- Authorise a hold with Stripe PaymentSheet (cards, Apple Pay, Google Pay, 3-D Secure handled by Stripe).
- Track each booking (requested, confirmed, done) and cancel with the exact fee shown first.
- Real-time chat for each booking, with unread badges. Review a pro once per finished job.

**Pros**
- New requests with what they earn after the 10% fee. Accept or decline.
- Mark the job complete from its start time, which captures the payment.
- Stripe Connect Express onboarding and status, plus payout history.

**Platform**
- Push notifications for new requests, acceptances, messages and next-day reminders, sent to each device by Firebase Installation ID. The server forgets devices FCM no longer knows.
- An hourly job sends reminders once and expires bookings whose payment was never completed, which frees their time.
- Light and dark themes. Controls have accessible roles and labels, and the end-to-end test drives the app through them.

## How a booking flows

```mermaid
sequenceDiagram
  autonumber
  participant C as Customer app
  participant F as Cloud Functions
  participant DB as Firestore
  participant S as Stripe
  participant P as Pro app

  C->>F: bookingCreate(pro, service, start, idempotencyKey)
  F->>F: recompute availability in the pro's zone
  F->>DB: transaction: create lock cells + booking (pendingPayment)
  F->>S: PaymentIntent, manual capture, fee + destination (idempotent)
  F-->>C: client secret
  C->>S: PaymentSheet authorises the hold
  S-->>F: webhook amount_capturable_updated (signed, de-duplicated)
  F->>DB: booking -> requested
  F-->>P: push "New booking request"
  P->>F: bookingRespond(accept)
  F->>DB: booking -> accepted
  F-->>C: push "accepted"
  Note over C,P: chat over Firestore, reminder the day before
  P->>F: bookingComplete (after the start time)
  F->>S: capture price, application fee 10%
  S-->>P: transfer to the pro's Connect account, then payout
```

Cancelling follows the same pattern. The function calls Stripe first with an idempotency key (release the hold, or capture only the late fee). It then moves the booking through the state machine and frees the lock cells. A crash between the two steps is safe to retry.

## Security model

| Data | Who can read | Who can write |
| --- | --- | --- |
| `pros/{id}` public profile | any signed-in user | the pro, except rating and Stripe fields |
| `proPrivate/{id}` Stripe account, payouts | the pro | Cloud Functions only |
| `bookings/{id}` | its customer and its pro | Cloud Functions; each side may only reset its own unread count to 0 |
| `bookings/{id}/messages` | its customer and its pro | those two, as themselves, with a server timestamp, once the card is authorised; no edits |
| `reviews/{bookingId}` | any signed-in user | Cloud Functions only (one per completed booking) |
| `locks`, `stripeEvents` | nobody | Cloud Functions only |

## Tech stack

| Area | Choice |
| --- | --- |
| App | Flutter 3.50, Dart 3.14, Material 3 (`material_ui`), Riverpod 3, go_router |
| Backend | Firebase: Firestore, Cloud Functions (TypeScript, Node 22), Auth, Cloud Messaging |
| Payments | Stripe Connect Express, destination charges with manual capture, PaymentSheet (`flutter_stripe`), signed webhooks |
| Time | `timezone` (app) and Luxon (server), same test fixtures |
| Quality | `flutter_test`, Vitest, `@firebase/rules-unit-testing`, the Firestore emulator, Playwright, GitHub Actions |

## Quality

| Check | What runs |
| --- | --- |
| `flutter analyze` and `dart format` | Lints plus `unawaited_futures`, a fixed format |
| `flutter test` | **37 tests**: slot engine on the shared fixtures (both DST changes, a +5:45 zone), cancellation policy and money, the demo backend's rules, Firestore mappers, and widget tests of whole flows through the real router (booking, accepting, cancelling, chat, review, notification banners) |
| `cd functions && npm test` | **48 tests on the Firestore emulator**: concurrent double booking, idempotent retries, server-side availability, payment failures freeing the slot, webhook replays and out-of-order events, decline, free and late cancellation, completion, reviews, push and dead-device cleanup, reminders, expiry, Connect onboarding, and **14 security-rules tests** acting as different users |
| `cd e2e && npm test` | Playwright drives both sides of a booking on the web build through the accessibility tree: book, authorise, accept as the pro, chat, review, payouts, dark mode. It fails on any page error. |

All of it runs in GitHub Actions on every push.

## Run it

**Demo mode (no accounts, no keys):**

```bash
git clone https://github.com/mubarizarshad6/flutter-firebase-booking-marketplace
cd flutter-firebase-booking-marketplace
flutter pub get
flutter run            # any device, or: flutter run -d chrome
```

You start as Dana, a customer. Go to **Account** and switch to **Pro** to act as Rosa, a cleaner, and accept the request you just made. Other demo pros accept and reply on their own after a few seconds. Payments are simulated and no card data is collected.

**With Firebase and Stripe (test mode):**

1. Create a Firebase project with Firestore, Auth (email/password) and Cloud Messaging, and enable Stripe Connect in your Stripe test account.
2. `cp env.example.json env.json` and fill in your Firebase web config and Stripe publishable key.
3. Set the function secrets: `firebase functions:secrets:set STRIPE_SECRET_KEY` and `STRIPE_WEBHOOK_SECRET`.
4. Deploy: `firebase deploy --only firestore,functions`.
5. Point a Stripe webhook (platform and Connect events) at the `stripeWebhook` function URL.
6. `flutter run --dart-define-from-file=env.json`

For local work, copy `functions/.secret.local.example` to `functions/.secret.local`, then `firebase emulators:start` and `"USE_EMULATORS": true` run Auth, Firestore and Functions on your machine.

## Project structure

```
lib/
  main.dart                     Chooses the demo or Firebase backend from build config
  src/domain/                   Models, slot engine, booking rules, money (pure Dart)
  src/data/backend.dart         The interface every screen uses
  src/data/firebase/            Firestore + callable functions, FCM, document mappers
  src/data/demo/                In-memory backend with the same rules, and seed data
  src/features/                 customer/, bookings/, pro/, account/
  src/ui/                       Theme, shared widgets, time formatting
functions/src/
  domain/                       Server copy of the slot engine and booking rules
  handlers/                     bookings, stripe (webhook, Connect), messaging (chat, reminders)
  adapters.ts, ports.ts         Stripe and FCM behind small interfaces
firestore.rules                 Security rules
test/fixtures/slots.json        Hand-worked availability cases shared by Dart and TypeScript
e2e/                            Playwright test of both sides on the web build, and the README demo recording
scripts/readme_media.py         Builds the README banner and screen strips from the test's screenshots
```

## Decisions and trade-offs

- **Hold now, capture later.** Customers trust a marketplace more when they are not charged for a job that has not happened. Card holds last about 7 days, so bookings are open for the next 7 days. A longer window would save the card (SetupIntent) and authorise closer to the date.
- **Lock cells instead of a query-then-write.** Firestore has no range constraints. Writing one document per 15-minute cell turns "do these times overlap?" into "do these documents already exist?", which a transaction answers atomically.
- **Destination charges.** The platform owns refunds and disputes, and pros need no Stripe integration of their own. Express onboarding keeps Stripe in charge of identity checks.
- **External call first, database second.** Stripe calls use idempotency keys and run before the Firestore update. Retrying after a partial failure repeats a no-op at Stripe instead of leaving money and state out of step.
- **Webhooks are facts, not commands.** Events are recorded once and only move a booking if the state machine allows it, so a late or replayed event changes nothing.
- **A demo backend behind the same interface.** Reviewers can try everything without accounts, and widget tests run fast and deterministically against real rules.

## Not included

There is no admin web dashboard: Stripe's dashboard covers refunds and disputes, and Firestore holds the rest. Push notifications cannot be shown end to end without a real device and Firebase project. The sending code and its trigger are tested with a fake messenger. Card payments with a real backend run on iOS and Android: the Stripe PaymentSheet is mobile-only, so the web build is used for the demo and the end-to-end test.

## License

MIT. See [LICENSE](LICENSE). Figtree font: SIL Open Font License, see `assets/fonts/OFL.txt`.
