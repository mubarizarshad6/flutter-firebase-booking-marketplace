import { initializeApp } from 'firebase-admin/app';
import { getFirestore } from 'firebase-admin/firestore';
import { setGlobalOptions } from 'firebase-functions/v2';
import { onDocumentCreated } from 'firebase-functions/v2/firestore';
import { onCall, onRequest } from 'firebase-functions/v2/https';
import { onSchedule } from 'firebase-functions/v2/scheduler';
import { defineSecret, defineString } from 'firebase-functions/params';

import { fcmMessenger, stripePayments } from './adapters.js';
import { cancelBooking, completeBooking, createBooking, proSchedule, respondToBooking, submitReview } from './handlers/bookings.js';
import { hourly, onMessageCreated } from './handlers/messaging.js';
import { assertSignedIn, handleStripeEvent, startOnboarding } from './handlers/stripe.js';
import type { Ctx } from './ports.js';

initializeApp();
setGlobalOptions({ region: 'us-central1', maxInstances: 20 });

const stripeKey = defineSecret('STRIPE_SECRET_KEY');
const webhookSecret = defineSecret('STRIPE_WEBHOOK_SECRET');
const returnUrl = defineString('ONBOARDING_RETURN_URL', { default: 'https://handy.example/onboarding/return' });
const refreshUrl = defineString('ONBOARDING_REFRESH_URL', { default: 'https://handy.example/onboarding/refresh' });

let cached: Ctx | null = null;
function ctx(): Ctx {
  cached ??= {
    db: getFirestore(),
    payments: stripePayments(stripeKey.value(), webhookSecret.value()),
    messenger: fcmMessenger,
    now: () => new Date(),
    config: { onboardingReturnUrl: returnUrl.value(), onboardingRefreshUrl: refreshUrl.value() },
  };
  return cached;
}

const secrets = [stripeKey, webhookSecret];
type Data = Record<string, unknown>;

export const bookingCreate = onCall<Data>({ secrets, enforceAppCheck: false }, (req) =>
  createBooking(ctx(), assertSignedIn(req.auth?.uid), req.data ?? {}),
);
export const scheduleGet = onCall<Data>({ secrets }, (req) => {
  assertSignedIn(req.auth?.uid);
  return proSchedule(ctx(), req.data ?? {});
});
export const bookingRespond = onCall<Data>({ secrets }, (req) => respondToBooking(ctx(), assertSignedIn(req.auth?.uid), req.data ?? {}));
export const bookingCancel = onCall<Data>({ secrets }, (req) => cancelBooking(ctx(), assertSignedIn(req.auth?.uid), req.data ?? {}));
export const bookingComplete = onCall<Data>({ secrets }, (req) => completeBooking(ctx(), assertSignedIn(req.auth?.uid), req.data ?? {}));
export const reviewSubmit = onCall<Data>({ secrets }, (req) => submitReview(ctx(), assertSignedIn(req.auth?.uid), req.data ?? {}));
export const connectOnboarding = onCall<Data>({ secrets }, (req) =>
  startOnboarding(ctx(), assertSignedIn(req.auth?.uid), (req.auth?.token.email as string | undefined) ?? null),
);

/** Stripe webhook: platform and Connect events. The raw body is needed for the signature. */
export const stripeWebhook = onRequest({ secrets }, async (req, res) => {
  const signature = req.header('stripe-signature');
  if (req.method !== 'POST' || !signature) {
    res.status(400).send('Bad request');
    return;
  }
  let event;
  try {
    event = ctx().payments.parseEvent(req.rawBody, signature);
  } catch {
    res.status(400).send('Invalid signature');
    return;
  }
  // A thrown error returns 500, and Stripe retries the delivery.
  const outcome = await handleStripeEvent(ctx(), event);
  res.json({ received: true, outcome });
});

export const chatMessageCreated = onDocumentCreated({ document: 'bookings/{bookingId}/messages/{messageId}', secrets }, async (event) => {
  const data = event.data?.data();
  if (!data) return;
  await onMessageCreated(ctx(), event.params.bookingId, { senderId: String(data.senderId), text: String(data.text) });
});

export const hourlyJobs = onSchedule({ schedule: 'every 60 minutes', secrets }, async () => {
  const result = await hourly(ctx());
  console.log(JSON.stringify({ message: 'hourly', ...result }));
});
