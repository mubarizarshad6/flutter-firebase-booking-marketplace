import { getApps, initializeApp } from 'firebase-admin/app';
import { getFirestore, Timestamp, type Firestore } from 'firebase-admin/firestore';

import type { ProDoc } from '../src/data.js';
import type { Ctx, Messenger, Payments, PushMessage } from '../src/ports.js';

export const PROJECT = 'demo-handy';

if (!process.env.FIRESTORE_EMULATOR_HOST) {
  throw new Error('Run these tests through `npm test`, which starts the Firestore emulator.');
}

export function db(): Firestore {
  if (!getApps().length) initializeApp({ projectId: PROJECT });
  return getFirestore();
}

export async function clearFirestore() {
  const host = process.env.FIRESTORE_EMULATOR_HOST;
  await fetch(`http://${host}/emulator/v1/projects/${PROJECT}/databases/(default)/documents`, { method: 'DELETE' });
}

/** Behaves like Stripe where it matters: the same idempotency key returns the same result. */
export class FakePayments implements Payments {
  readonly authorizations = new Map<string, { paymentIntentId: string; amount: number; applicationFee: number; destination: string }>();
  readonly captures: { paymentIntentId: string; amount: number; applicationFee: number }[] = [];
  readonly releases: string[] = [];
  private seen = new Set<string>();
  failAuthorize = false;

  async createExpressAccount({ proId }: { proId: string }) {
    return { accountId: `acct_${proId}` };
  }
  async createOnboardingLink({ accountId, returnUrl }: { accountId: string; returnUrl: string }) {
    return { url: `https://connect.stripe.test/setup/${accountId}?return=${encodeURIComponent(returnUrl)}` };
  }
  async authorize(args: { amount: number; applicationFee: number; destination: string; idempotencyKey: string }) {
    if (this.failAuthorize) throw new Error('card_declined');
    const existing = this.authorizations.get(args.idempotencyKey);
    const pi = existing ?? { paymentIntentId: `pi_${this.authorizations.size + 1}`, amount: args.amount, applicationFee: args.applicationFee, destination: args.destination };
    this.authorizations.set(args.idempotencyKey, pi);
    return { paymentIntentId: pi.paymentIntentId, clientSecret: `${pi.paymentIntentId}_secret` };
  }
  async capture(args: { paymentIntentId: string; amount: number; applicationFee: number; idempotencyKey: string }) {
    if (this.seen.has(args.idempotencyKey)) return;
    this.seen.add(args.idempotencyKey);
    this.captures.push({ paymentIntentId: args.paymentIntentId, amount: args.amount, applicationFee: args.applicationFee });
  }
  async release(args: { paymentIntentId: string; idempotencyKey: string }) {
    if (this.seen.has(args.idempotencyKey)) return;
    this.seen.add(args.idempotencyKey);
    this.releases.push(args.paymentIntentId);
  }
  parseEvent(): never {
    throw new Error('not used in tests');
  }
}

export class FakeMessenger implements Messenger {
  readonly sent: { tokens: string[]; message: PushMessage }[] = [];
  invalid = new Set<string>();
  async send(tokens: string[], message: PushMessage) {
    this.sent.push({ tokens, message });
    return { invalidTokens: tokens.filter((t) => this.invalid.has(t)) };
  }
}

/** Friday 4 December 2026, 6:00 in Chicago. */
export const NOW = new Date('2026-12-04T12:00:00Z');
/** Monday 7 December 2026, 9:00 in Chicago: a valid slot for the seeded pro. */
export const MONDAY_9AM = '2026-12-07T15:00:00Z';

export function makeCtx(now = NOW) {
  const payments = new FakePayments();
  const messenger = new FakeMessenger();
  const clock = { now };
  const ctx: Ctx = {
    db: db(),
    payments,
    messenger,
    now: () => clock.now,
    config: { onboardingReturnUrl: 'https://handy.test/return', onboardingRefreshUrl: 'https://handy.test/refresh' },
  };
  return { ctx, payments, messenger, clock };
}

export async function seedPro(id = 'pro-rosa', overrides: Partial<ProDoc> = {}) {
  const pro: ProDoc = {
    name: 'Rosa Delgado',
    headline: 'Deep cleans and move-outs',
    bio: '',
    category: 'cleaning',
    city: 'Austin, TX',
    timeZone: 'America/Chicago',
    services: [
      { id: 'standard', name: 'Standard clean', durationMinutes: 120, priceCents: 12000 },
      { id: 'quick', name: 'Quick tidy', durationMinutes: 60, priceCents: 6500 },
    ],
    weeklyHours: { '1': [{ start: 540, end: 1020 }], '2': [{ start: 540, end: 1020 }] },
    timeOff: [],
    ratingSum: 0,
    ratingCount: 0,
    chargesEnabled: true,
    payoutsEnabled: true,
    ...overrides,
  };
  await db().doc(`pros/${id}`).set(pro);
  await db().doc(`proPrivate/${id}`).set({ stripeAccountId: `acct_${id}` });
  return pro;
}

export async function seedUser(uid: string, displayName: string, role: 'customer' | 'pro' = 'customer') {
  await db().doc(`users/${uid}`).set({ displayName, role });
}

export const at = (iso: string) => Timestamp.fromDate(new Date(iso));
