import { beforeEach, describe, expect, it } from 'vitest';

import { cancelBooking, completeBooking, createBooking, proSchedule, respondToBooking, submitReview } from '../src/handlers/bookings.js';
import { hourly, onMessageCreated } from '../src/handlers/messaging.js';
import { handleStripeEvent, startOnboarding } from '../src/handlers/stripe.js';
import type { PaymentEvent } from '../src/ports.js';
import { clearFirestore, db, makeCtx, MONDAY_9AM, seedPro, seedUser } from './helpers.js';

const PRO = 'pro-rosa';
const DANA = 'cust-dana';
const LEO = 'cust-leo';

let key = 0;
const book = (ctx: ReturnType<typeof makeCtx>['ctx'], uid: string, start = MONDAY_9AM, serviceId = 'standard', idempotencyKey = `key-${++key}-abcdef`) =>
  createBooking(ctx, uid, { proId: PRO, serviceId, start, idempotencyKey });

const booking = async (id: string) => (await db().doc(`bookings/${id}`).get()).data()!;
const locks = async () => (await db().collection('locks').get()).size;

const authorised = (bookingId: string, id = `evt_${bookingId}`): PaymentEvent => ({
  id,
  type: 'payment_intent.amount_capturable_updated',
  created: 1,
  object: { id: 'pi', metadata: { bookingId } },
});

/** Books and walks the booking to "accepted", as the webhook and the pro would. */
async function acceptedBooking(t: ReturnType<typeof makeCtx>, start = MONDAY_9AM) {
  const { bookingId } = await book(t.ctx, DANA, start);
  await handleStripeEvent(t.ctx, authorised(bookingId));
  await respondToBooking(t.ctx, PRO, { bookingId, accept: true });
  return bookingId;
}

beforeEach(async () => {
  await clearFirestore();
  await seedPro(PRO);
  await seedUser(DANA, 'Dana Whitfield');
  await seedUser(LEO, 'Leo Park');
  await seedUser(PRO, 'Rosa Delgado', 'pro');
});

describe('creating a booking', () => {
  it('holds the price on the card with the platform fee routed to the pro, and locks the time', async () => {
    const t = makeCtx();
    const result = await book(t.ctx, DANA);

    expect(result).toMatchObject({ status: 'pendingPayment', clientSecret: 'pi_1_secret' });
    expect([...t.payments.authorizations.values()]).toEqual([{ paymentIntentId: 'pi_1', amount: 12000, applicationFee: 1200, destination: 'acct_pro-rosa' }]);
    expect(await booking(result.bookingId)).toMatchObject({ status: 'pendingPayment', priceCents: 12000, customerName: 'Dana Whitfield', paymentIntentId: 'pi_1' });
    expect(await locks()).toBe(8); // 2 hours = 8 cells of 15 minutes
  });

  it('is idempotent: a double tap or retry gives the same booking and the same PaymentIntent', async () => {
    const t = makeCtx();
    const first = await book(t.ctx, DANA, MONDAY_9AM, 'standard', 'retry-key-123456');
    const again = await book(t.ctx, DANA, MONDAY_9AM, 'standard', 'retry-key-123456');

    expect(again).toEqual(first);
    expect(t.payments.authorizations.size).toBe(1);
    expect((await db().collection('bookings').get()).size).toBe(1);
  });

  it('lets exactly one of two customers win overlapping times, even at the same instant', async () => {
    const t = makeCtx();
    const results = await Promise.allSettled([
      book(t.ctx, DANA, '2026-12-07T15:00:00Z'),
      book(t.ctx, LEO, '2026-12-07T16:00:00Z'), // overlaps the last hour of Dana's 2-hour clean
    ]);

    expect(results.filter((r) => r.status === 'fulfilled')).toHaveLength(1);
    const loser = results.find((r) => r.status === 'rejected') as PromiseRejectedResult;
    expect(loser.reason).toMatchObject({ code: 'already-exists' });
    expect((await db().collection('bookings').get()).size).toBe(1);
  });

  it('allows back-to-back bookings that only touch', async () => {
    const t = makeCtx();
    await book(t.ctx, DANA, '2026-12-07T15:00:00Z');
    await expect(book(t.ctx, LEO, '2026-12-07T17:00:00Z')).resolves.toMatchObject({ status: 'pendingPayment' });
  });

  it('recomputes availability on the server', async () => {
    const t = makeCtx();
    await expect(book(t.ctx, DANA, '2026-12-07T13:00:00Z')).rejects.toMatchObject({ code: 'failed-precondition' }); // 7am, before hours
    await expect(book(t.ctx, DANA, '2026-12-07T15:10:00Z')).rejects.toMatchObject({ code: 'failed-precondition' }); // off the grid
    await expect(book(t.ctx, DANA, '2026-12-14T15:00:00Z')).rejects.toMatchObject({ code: 'failed-precondition' }); // beyond 7 days
    await expect(book(t.ctx, PRO)).rejects.toMatchObject({ code: 'failed-precondition' }); // booking yourself
  });

  it('refuses pros whose Stripe account cannot take payments yet', async () => {
    await seedPro(PRO, { chargesEnabled: false });
    await expect(book(makeCtx().ctx, DANA)).rejects.toMatchObject({ code: 'failed-precondition' });
  });

  it('frees the time again when the payment cannot start', async () => {
    const t = makeCtx();
    t.payments.failAuthorize = true;
    await expect(book(t.ctx, DANA)).rejects.toMatchObject({ code: 'unavailable' });
    expect(await locks()).toBe(0);

    t.payments.failAuthorize = false;
    await expect(book(t.ctx, LEO)).resolves.toMatchObject({ status: 'pendingPayment' });
  });
});

describe('Stripe webhook events', () => {
  it('moves the booking to requested once the card is authorised, and tells the pro', async () => {
    const t = makeCtx();
    await db().doc(`users/${PRO}/devices/fid-rosa`).set({ platform: 'ios' });
    const { bookingId } = await book(t.ctx, DANA);

    expect(await handleStripeEvent(t.ctx, authorised(bookingId))).toBe('processed');
    expect(await booking(bookingId)).toMatchObject({ status: 'requested' });
    expect(t.messenger.sent.at(-1)).toMatchObject({ fids: ['fid-rosa'], message: { title: 'New booking request' } });
  });

  it('ignores replays and events that arrive after the booking moved on', async () => {
    const t = makeCtx();
    const { bookingId } = await book(t.ctx, DANA);
    await handleStripeEvent(t.ctx, authorised(bookingId, 'evt_1'));

    expect(await handleStripeEvent(t.ctx, authorised(bookingId, 'evt_1'))).toBe('duplicate');
    await cancelBooking(t.ctx, DANA, { bookingId });
    expect(await handleStripeEvent(t.ctx, authorised(bookingId, 'evt_2'))).toBe('ignored');
    expect(await booking(bookingId)).toMatchObject({ status: 'cancelled' });
  });

  it('marks failed payments and releases the time', async () => {
    const t = makeCtx();
    const { bookingId } = await book(t.ctx, DANA);
    await handleStripeEvent(t.ctx, { id: 'evt_f', type: 'payment_intent.payment_failed', created: 1, object: { metadata: { bookingId } } });
    expect(await booking(bookingId)).toMatchObject({ status: 'paymentFailed' });
    expect(await locks()).toBe(0);
  });

  it('mirrors the Connect account status onto the public profile', async () => {
    const t = makeCtx();
    await seedPro(PRO, { chargesEnabled: false, payoutsEnabled: false });
    await handleStripeEvent(t.ctx, { id: 'evt_a', type: 'account.updated', created: 1, object: { id: 'acct_pro-rosa', charges_enabled: true, payouts_enabled: true } });
    expect((await db().doc(`pros/${PRO}`).get()).data()).toMatchObject({ chargesEnabled: true, payoutsEnabled: true });
  });

  it('records payouts for the pro', async () => {
    const t = makeCtx();
    await handleStripeEvent(t.ctx, {
      id: 'evt_p',
      type: 'payout.paid',
      account: 'acct_pro-rosa',
      created: 1,
      object: { id: 'po_1', amount: 10800, arrival_date: 1765497600 },
    });
    expect((await db().doc(`proPrivate/${PRO}/payouts/po_1`).get()).data()).toMatchObject({ amountCents: 10800, status: 'paid' });
  });
});

describe('the pro responds', () => {
  it('declining releases the hold and frees the slot', async () => {
    const t = makeCtx();
    const { bookingId } = await book(t.ctx, DANA);
    await handleStripeEvent(t.ctx, authorised(bookingId));

    await respondToBooking(t.ctx, PRO, { bookingId, accept: false });
    expect(t.payments.releases).toEqual(['pi_1']);
    expect(await booking(bookingId)).toMatchObject({ status: 'declined' });
    expect(await locks()).toBe(0);
  });

  it('only the pro can respond, and only to a request', async () => {
    const t = makeCtx();
    const { bookingId } = await book(t.ctx, DANA);
    await expect(respondToBooking(t.ctx, PRO, { bookingId, accept: true })).rejects.toMatchObject({ code: 'failed-precondition' });
    await handleStripeEvent(t.ctx, authorised(bookingId));
    await expect(respondToBooking(t.ctx, DANA, { bookingId, accept: true })).rejects.toMatchObject({ code: 'permission-denied' });
    await expect(respondToBooking(t.ctx, LEO, { bookingId, accept: true })).rejects.toMatchObject({ code: 'not-found' });
  });
});

describe('cancelling', () => {
  it('is free 24 hours or more before the start', async () => {
    const t = makeCtx();
    const bookingId = await acceptedBooking(t);
    const result = await cancelBooking(t.ctx, DANA, { bookingId });

    expect(result).toEqual({ status: 'cancelled', feeCents: 0 });
    expect(t.payments.releases).toEqual(['pi_1']);
    expect(t.payments.captures).toEqual([]);
    expect(await locks()).toBe(0);
  });

  it('captures a 25% late fee (with the platform fee on it) inside 24 hours', async () => {
    const t = makeCtx();
    const bookingId = await acceptedBooking(t);
    t.clock.now = new Date('2026-12-06T20:00:00Z'); // 19 hours before

    const result = await cancelBooking(t.ctx, DANA, { bookingId });
    expect(result).toEqual({ status: 'cancelled', feeCents: 3000 });
    expect(t.payments.captures).toEqual([{ paymentIntentId: 'pi_1', amount: 3000, applicationFee: 300 }]);
    expect(await booking(bookingId)).toMatchObject({ capturedCents: 3000 });
  });

  it('never charges the customer when the pro cancels', async () => {
    const t = makeCtx();
    const bookingId = await acceptedBooking(t);
    t.clock.now = new Date('2026-12-07T14:00:00Z');
    await expect(cancelBooking(t.ctx, PRO, { bookingId })).resolves.toEqual({ status: 'cancelled', feeCents: 0 });
    expect(t.payments.captures).toEqual([]);
  });
});

describe('completing and reviewing', () => {
  it('captures the full price only after the job starts, then accepts one review', async () => {
    const t = makeCtx();
    const bookingId = await acceptedBooking(t);
    await expect(completeBooking(t.ctx, PRO, { bookingId })).rejects.toMatchObject({ code: 'failed-precondition' });

    t.clock.now = new Date('2026-12-07T17:05:00Z');
    await completeBooking(t.ctx, PRO, { bookingId });
    expect(t.payments.captures).toEqual([{ paymentIntentId: 'pi_1', amount: 12000, applicationFee: 1200 }]);

    await expect(submitReview(t.ctx, PRO, { bookingId, rating: 5 })).rejects.toMatchObject({ code: 'permission-denied' });
    await expect(submitReview(t.ctx, DANA, { bookingId, rating: 6 })).rejects.toMatchObject({ code: 'invalid-argument' });
    await submitReview(t.ctx, DANA, { bookingId, rating: 5, text: 'Spotless.' });
    await expect(submitReview(t.ctx, DANA, { bookingId, rating: 1 })).rejects.toMatchObject({ code: 'already-exists' });

    expect((await db().doc(`pros/${PRO}`).get()).data()).toMatchObject({ ratingSum: 5, ratingCount: 1 });
    expect((await db().doc(`reviews/${bookingId}`).get()).data()).toMatchObject({ rating: 5, customerName: 'Dana', text: 'Spotless.' });
  });
});

describe('chat, reminders and housekeeping', () => {
  it('counts unread messages for the other side and pushes to their devices, forgetting unknown ones', async () => {
    const t = makeCtx();
    const bookingId = await acceptedBooking(t);
    await db().doc(`users/${PRO}/devices/live`).set({ platform: 'ios' });
    await db().doc(`users/${PRO}/devices/dead`).set({ platform: 'android' });
    t.messenger.invalid.add('dead');

    await onMessageCreated(t.ctx, bookingId, { senderId: DANA, text: 'The side gate is unlocked.' });
    expect(await booking(bookingId)).toMatchObject({ unreadPro: 1, unreadCustomer: 0, lastMessage: 'The side gate is unlocked.' });
    expect(t.messenger.sent.at(-1)?.message).toMatchObject({ title: 'Dana Whitfield', body: 'The side gate is unlocked.' });
    expect((await db().collection(`users/${PRO}/devices`).get()).docs.map((d) => d.id)).toEqual(['live']);
  });

  it('sends one reminder about 24 hours ahead and expires abandoned payments', async () => {
    const t = makeCtx();
    const bookingId = await acceptedBooking(t);
    const abandoned = (await book(t.ctx, LEO, '2026-12-08T15:00:00Z')).bookingId;

    t.clock.now = new Date('2026-12-06T15:30:00Z'); // 23.5 hours before Dana's job
    expect(await hourly(t.ctx)).toEqual({ reminded: 1, expired: 1 });
    expect(await hourly(t.ctx)).toEqual({ reminded: 0, expired: 0 });
    expect(await booking(bookingId)).toMatchObject({ reminderSent: true });
    expect(await booking(abandoned)).toMatchObject({ status: 'paymentFailed' });
  });
});

describe('Stripe Connect onboarding', () => {
  it('creates the account once and returns a link to the server-configured return URL', async () => {
    const t = makeCtx();
    await db().doc(`proPrivate/${PRO}`).delete();
    const first = await startOnboarding(t.ctx, PRO, 'rosa@example.com');
    await startOnboarding(t.ctx, PRO, 'rosa@example.com');

    expect(first.url).toContain('acct_pro-rosa');
    expect(first.url).toContain(encodeURIComponent('https://handy.test/return'));
    expect((await db().doc(`proPrivate/${PRO}`).get()).data()).toEqual({ stripeAccountId: 'acct_pro-rosa' });
    await expect(startOnboarding(t.ctx, DANA, null)).rejects.toMatchObject({ code: 'not-found' });
  });
});

describe('public schedule', () => {
  it('shows open bookings as bare time ranges, without customer details', async () => {
    const t = makeCtx();
    await book(t.ctx, DANA, '2026-12-07T15:00:00Z');
    const cancelled = (await book(t.ctx, LEO, '2026-12-08T15:00:00Z')).bookingId;
    await cancelBooking(t.ctx, LEO, { bookingId: cancelled });

    const { busy } = await proSchedule(t.ctx, { proId: PRO });
    expect(busy).toEqual([{ start: '2026-12-07T15:00:00.000Z', end: '2026-12-07T17:00:00.000Z' }]);
  });
});
