import { HttpsError } from 'firebase-functions/v2/https';

import { getOrThrow, notify, refs, releaseLocks, ts } from '../data.js';
import { canMove } from '../domain/rules.js';
import type { Ctx, PaymentEvent } from '../ports.js';

/** Creates the pro's Stripe Express account on first use and returns an onboarding link. */
export async function startOnboarding(ctx: Ctx, uid: string, email: string | null) {
  const r = refs(ctx.db);
  await getOrThrow(r.pro(uid), 'Pro profile');
  let accountId = (await r.proPrivate(uid).get()).data()?.stripeAccountId;
  if (!accountId) {
    ({ accountId } = await ctx.payments.createExpressAccount({ proId: uid, email, idempotencyKey: `account-${uid}` }));
    await r.proPrivate(uid).set({ stripeAccountId: accountId }, { merge: true });
  }
  // Return URLs come from server config, never from the client (no open redirect).
  return ctx.payments.createOnboardingLink({ accountId, returnUrl: ctx.config.onboardingReturnUrl, refreshUrl: ctx.config.onboardingRefreshUrl });
}

type Outcome = 'processed' | 'duplicate' | 'ignored';

/**
 * Applies a verified Stripe webhook event.
 *
 * Stripe delivers at least once and in any order. Each event id is recorded
 * after it is handled, and every change goes through the booking state machine,
 * so a replay or a late "authorised" after a cancellation changes nothing.
 */
export async function handleStripeEvent(ctx: Ctx, event: PaymentEvent): Promise<Outcome> {
  const r = refs(ctx.db);
  if ((await r.event(event.id).get()).exists) return 'duplicate';

  const outcome = await apply(ctx, event);
  await r.event(event.id).set({ type: event.type, receivedAt: ts(ctx.now()), outcome });
  return outcome;
}

async function apply(ctx: Ctx, event: PaymentEvent): Promise<Outcome> {
  const r = refs(ctx.db);
  const o = event.object;

  switch (event.type) {
    case 'payment_intent.amount_capturable_updated': {
      const bookingId = (o.metadata as Record<string, string> | undefined)?.bookingId;
      if (!bookingId) return 'ignored';
      const moved = await moveIf(ctx, bookingId, 'pendingPayment', 'requested');
      if (moved) {
        await notify(ctx, moved.proId, {
          title: 'New booking request',
          body: `${moved.customerName} wants ${moved.serviceName}. Accept or decline in Handy.`,
          data: { bookingId },
        });
      }
      return moved ? 'processed' : 'ignored';
    }

    case 'payment_intent.payment_failed':
    case 'payment_intent.canceled': {
      const bookingId = (o.metadata as Record<string, string> | undefined)?.bookingId;
      if (!bookingId) return 'ignored';
      const moved = await moveIf(ctx, bookingId, 'pendingPayment', 'paymentFailed');
      if (!moved) return 'ignored';
      await releaseLocks(ctx.db, moved, bookingId);
      await notify(ctx, moved.customerId, { title: 'Payment not completed', body: 'Your card was not charged. Try booking again.', data: { bookingId } });
      return 'processed';
    }

    case 'account.updated': {
      const accountId = o.id as string;
      const owners = await ctx.db.collection('proPrivate').where('stripeAccountId', '==', accountId).limit(1).get();
      const proId = owners.docs[0]?.id;
      if (!proId) return 'ignored';
      await r.pro(proId).update({ chargesEnabled: o.charges_enabled === true, payoutsEnabled: o.payouts_enabled === true });
      return 'processed';
    }

    case 'payout.paid':
    case 'payout.failed': {
      if (!event.account) return 'ignored';
      const owners = await ctx.db.collection('proPrivate').where('stripeAccountId', '==', event.account).limit(1).get();
      const proId = owners.docs[0]?.id;
      if (!proId) return 'ignored';
      await r.payout(proId, o.id as string).set({
        amountCents: o.amount as number,
        arrivalDate: ts(new Date((o.arrival_date as number) * 1000)),
        status: event.type === 'payout.paid' ? 'paid' : 'failed',
        updatedAt: ts(ctx.now()),
      });
      return 'processed';
    }

    default:
      return 'ignored';
  }
}

async function moveIf(ctx: Ctx, bookingId: string, from: 'pendingPayment', to: 'requested' | 'paymentFailed') {
  const ref = refs(ctx.db).booking(bookingId);
  return ctx.db.runTransaction(async (tx) => {
    const b = (await tx.get(ref)).data();
    if (!b || b.status !== from || !canMove(from, to)) return null;
    tx.update(ref, { status: to, updatedAt: ts(ctx.now()) });
    return b;
  });
}

export function assertSignedIn(uid: string | undefined): string {
  if (!uid) throw new HttpsError('unauthenticated', 'Sign in first');
  return uid;
}
