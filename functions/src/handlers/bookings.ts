import { createHash } from 'node:crypto';

import { FieldValue } from 'firebase-admin/firestore';
import { HttpsError } from 'firebase-functions/v2/https';

import { getOrThrow, notify, refs, releaseLocks, ts, type BookingDoc } from '../data.js';
import { canMove, platformFee, quoteCancellation } from '../domain/rules.js';
import { isBookableStart, lockCells } from '../domain/slots.js';
import type { Ctx } from '../ports.js';

const ID = /^[A-Za-z0-9_-]{1,64}$/;

function str(value: unknown, field: string, pattern = ID): string {
  if (typeof value !== 'string' || !pattern.test(value)) throw new HttpsError('invalid-argument', `${field} is invalid`);
  return value;
}

const fmt = (d: Date, timeZone: string) =>
  d.toLocaleString('en-US', { timeZone, weekday: 'short', month: 'short', day: 'numeric', hour: 'numeric', minute: '2-digit' });

/**
 * Creates a booking and authorises (holds) the price on the customer's card.
 *
 * - The same idempotencyKey from the same user always maps to the same booking
 *   and the same PaymentIntent, so a double tap or a retry on a bad connection
 *   never creates a second booking or a second charge.
 * - The time is claimed by creating one lock document per 15-minute cell inside
 *   a transaction. Two customers racing for overlapping times cannot both win.
 * - The server recomputes availability; the app's slot list is only a suggestion.
 */
export async function createBooking(ctx: Ctx, uid: string, input: Record<string, unknown>) {
  const proId = str(input.proId, 'proId');
  const serviceId = str(input.serviceId, 'serviceId');
  const key = str(input.idempotencyKey, 'idempotencyKey', /^[A-Za-z0-9-]{8,64}$/);
  const start = new Date(str(input.start, 'start', /^\d{4}-\d{2}-\d{2}T[\d:.]+Z$/));
  if (Number.isNaN(start.getTime())) throw new HttpsError('invalid-argument', 'start is invalid');
  if (proId === uid) throw new HttpsError('failed-precondition', 'You cannot book yourself');

  const r = refs(ctx.db);
  const bookingId = createHash('sha256').update(`${uid}:${key}`).digest('hex').slice(0, 24);
  const bookingRef = r.booking(bookingId);

  const existing = (await bookingRef.get()).data();
  if (existing) {
    if (existing.customerId !== uid) throw new HttpsError('permission-denied', 'Not your booking');
    if (existing.status !== 'pendingPayment' || !existing.paymentIntentId) return { bookingId, clientSecret: null, status: existing.status };
    // Same key to Stripe returns the same PaymentIntent and client secret.
    const pi = await authorizeFor(ctx, bookingId, existing);
    return { bookingId, clientSecret: pi.clientSecret, status: existing.status };
  }

  const pro = await getOrThrow(r.pro(proId), 'Pro');
  const account = (await r.proPrivate(proId).get()).data()?.stripeAccountId;
  if (!pro.chargesEnabled || !account) throw new HttpsError('failed-precondition', 'This pro cannot take bookings yet');
  const service = pro.services.find((s) => s.id === serviceId);
  if (!service) throw new HttpsError('not-found', 'Service not found');

  const now = ctx.now();
  const timeOff = pro.timeOff.map((t) => ({ start: t.start.toDate(), end: t.end.toDate() }));
  const bookable = isBookableStart({
    weeklyHours: pro.weeklyHours,
    timeZone: pro.timeZone,
    durationMinutes: service.durationMinutes,
    now,
    busy: timeOff,
    start,
  });
  if (!bookable) throw new HttpsError('failed-precondition', 'That time is not available');

  const end = new Date(start.getTime() + service.durationMinutes * 60_000);
  const cells = lockCells(start, end);
  const customerName = ((await r.user(uid).get()).get('displayName') as string | undefined) ?? 'Customer';

  const doc: BookingDoc = {
    customerId: uid,
    customerName,
    proId,
    proName: pro.name,
    serviceId,
    serviceName: service.name,
    timeZone: pro.timeZone,
    start: ts(start),
    end: ts(end),
    priceCents: service.priceCents,
    status: 'pendingPayment',
    paymentIntentId: null,
    lockCells: cells,
    capturedCents: 0,
    refundNote: null,
    lastMessage: null,
    unreadCustomer: 0,
    unreadPro: 0,
    reviewed: false,
    reminderSent: false,
    createdAt: ts(now),
    updatedAt: ts(now),
  };

  await ctx.db.runTransaction(async (tx) => {
    const lockRefs = cells.map((c) => r.lock(proId, c));
    const locks = await tx.getAll(...lockRefs);
    if (locks.some((l) => l.exists)) throw new HttpsError('already-exists', 'Someone just booked that time. Pick another slot.');
    lockRefs.forEach((ref) => tx.create(ref, { bookingId, proId, createdAt: ts(now) }));
    tx.create(bookingRef, doc);
  });

  try {
    const pi = await authorizeFor(ctx, bookingId, doc, account);
    await bookingRef.update({ paymentIntentId: pi.paymentIntentId, updatedAt: ts(ctx.now()) });
    return { bookingId, clientSecret: pi.clientSecret, status: 'pendingPayment' as const };
  } catch (error) {
    await bookingRef.update({ status: 'paymentFailed', updatedAt: ts(ctx.now()) });
    await releaseLocks(ctx.db, doc, bookingId);
    throw new HttpsError('unavailable', 'The payment could not be started. Try again.', String(error));
  }
}

async function authorizeFor(ctx: Ctx, bookingId: string, b: BookingDoc, account?: string) {
  const destination = account ?? (await refs(ctx.db).proPrivate(b.proId).get()).data()?.stripeAccountId;
  if (!destination) throw new HttpsError('failed-precondition', 'Pro has no payout account');
  return ctx.payments.authorize({
    amount: b.priceCents,
    applicationFee: platformFee(b.priceCents),
    destination,
    idempotencyKey: `authorize-${bookingId}`,
    metadata: { bookingId, proId: b.proId, customerId: b.customerId },
  });
}

async function loadForAction(ctx: Ctx, uid: string, input: Record<string, unknown>) {
  const bookingId = str(input.bookingId, 'bookingId');
  const booking = await getOrThrow(refs(ctx.db).booking(bookingId), 'Booking');
  const role = booking.customerId === uid ? 'customer' : booking.proId === uid ? 'pro' : null;
  if (!role) throw new HttpsError('not-found', 'Booking not found');
  return { bookingId, booking, role } as const;
}

/** Moves the status in a transaction, refusing if someone else moved it first. */
async function move(ctx: Ctx, bookingId: string, from: BookingDoc['status'][], to: BookingDoc['status'], extra: Partial<BookingDoc> = {}) {
  await ctx.db.runTransaction(async (tx) => {
    const ref = refs(ctx.db).booking(bookingId);
    const current = (await tx.get(ref)).data();
    if (!current || !from.includes(current.status) || !canMove(current.status, to)) {
      throw new HttpsError('failed-precondition', `This booking is ${current?.status ?? 'missing'} and cannot become ${to}`);
    }
    tx.update(ref, { ...extra, status: to, updatedAt: ts(ctx.now()) });
  });
}

/** The pro accepts or declines a request. Declining releases the customer's hold. */
export async function respondToBooking(ctx: Ctx, uid: string, input: Record<string, unknown>) {
  const { bookingId, booking, role } = await loadForAction(ctx, uid, input);
  if (role !== 'pro') throw new HttpsError('permission-denied', 'Only the pro can respond');
  if (typeof input.accept !== 'boolean') throw new HttpsError('invalid-argument', 'accept must be true or false');
  if (booking.status !== 'requested') throw new HttpsError('failed-precondition', `This booking is ${booking.status}`);

  if (input.accept) {
    await move(ctx, bookingId, ['requested'], 'accepted');
    await notify(ctx, booking.customerId, {
      title: `${booking.proName} accepted your booking`,
      body: `${booking.serviceName}, ${fmt(booking.start.toDate(), booking.timeZone)}`,
      data: { bookingId },
    });
    return { status: 'accepted' };
  }

  // External effect first, idempotent; the database follows. A retry after a
  // crash between the two repeats a no-op at Stripe and then updates the doc.
  if (booking.paymentIntentId) await ctx.payments.release({ paymentIntentId: booking.paymentIntentId, idempotencyKey: `decline-${bookingId}` });
  await move(ctx, bookingId, ['requested'], 'declined', { refundNote: 'Declined by the pro. The card hold was released.' });
  await releaseLocks(ctx.db, booking, bookingId);
  await notify(ctx, booking.customerId, { title: 'Booking declined', body: `${booking.proName} can't make that time. Your card was not charged.`, data: { bookingId } });
  return { status: 'declined' };
}

/** Either side cancels. Late customer cancellations capture a fee from the hold. */
export async function cancelBooking(ctx: Ctx, uid: string, input: Record<string, unknown>) {
  const { bookingId, booking, role } = await loadForAction(ctx, uid, input);
  if (!['pendingPayment', 'requested', 'accepted'].includes(booking.status)) {
    throw new HttpsError('failed-precondition', `This booking is ${booking.status}`);
  }
  const quote = quoteCancellation({ status: booking.status, start: booking.start.toDate(), price: booking.priceCents, by: role, now: ctx.now() });

  if (booking.paymentIntentId) {
    if (quote.kind === 'chargeLateFee') {
      await ctx.payments.capture({
        paymentIntentId: booking.paymentIntentId,
        amount: quote.fee,
        applicationFee: platformFee(quote.fee),
        idempotencyKey: `cancel-${bookingId}`,
      });
    } else {
      await ctx.payments.release({ paymentIntentId: booking.paymentIntentId, idempotencyKey: `cancel-${bookingId}` });
    }
  }

  const note =
    quote.kind === 'chargeLateFee'
      ? `Cancelled less than 24 hours before the start. A late fee of $${(quote.fee / 100).toFixed(2)} was charged; the rest of the hold was released.`
      : role === 'pro'
        ? 'Cancelled by the pro. The card hold was released.'
        : 'Cancelled. The card hold was released and nothing was charged.';
  await move(ctx, bookingId, ['pendingPayment', 'requested', 'accepted'], 'cancelled', { capturedCents: quote.fee, refundNote: note });
  await releaseLocks(ctx.db, booking, bookingId);

  const other = role === 'customer' ? booking.proId : booking.customerId;
  const who = role === 'customer' ? booking.customerName : booking.proName;
  await notify(ctx, other, { title: 'Booking cancelled', body: `${who} cancelled ${booking.serviceName}.`, data: { bookingId } });
  return { status: 'cancelled', feeCents: quote.fee };
}

/** The pro finishes the job: the full price is captured and paid out minus the fee. */
export async function completeBooking(ctx: Ctx, uid: string, input: Record<string, unknown>) {
  const { bookingId, booking, role } = await loadForAction(ctx, uid, input);
  if (role !== 'pro') throw new HttpsError('permission-denied', 'Only the pro can complete a job');
  if (booking.status !== 'accepted') throw new HttpsError('failed-precondition', `This booking is ${booking.status}`);
  if (ctx.now() < booking.start.toDate()) throw new HttpsError('failed-precondition', 'The job has not started yet');
  if (!booking.paymentIntentId) throw new HttpsError('failed-precondition', 'No payment to capture');

  await ctx.payments.capture({
    paymentIntentId: booking.paymentIntentId,
    amount: booking.priceCents,
    applicationFee: platformFee(booking.priceCents),
    idempotencyKey: `complete-${bookingId}`,
  });
  await move(ctx, bookingId, ['accepted'], 'completed', { capturedCents: booking.priceCents });
  await notify(ctx, booking.customerId, { title: 'Job complete', body: `How did ${booking.proName} do? Leave a review.`, data: { bookingId } });
  return { status: 'completed' };
}

/** One review per completed booking, by its customer. Updates the pro's rating atomically. */
export async function submitReview(ctx: Ctx, uid: string, input: Record<string, unknown>) {
  const { bookingId, booking, role } = await loadForAction(ctx, uid, input);
  if (role !== 'customer') throw new HttpsError('permission-denied', 'Only the customer can review');
  const rating = input.rating;
  if (typeof rating !== 'number' || !Number.isInteger(rating) || rating < 1 || rating > 5) {
    throw new HttpsError('invalid-argument', 'Rating must be 1 to 5');
  }
  const text = typeof input.text === 'string' ? input.text.trim().slice(0, 1000) : '';
  const r = refs(ctx.db);

  await ctx.db.runTransaction(async (tx) => {
    const current = (await tx.get(r.booking(bookingId))).data();
    if (current?.status !== 'completed') throw new HttpsError('failed-precondition', 'Only completed jobs can be reviewed');
    if (current.reviewed) throw new HttpsError('already-exists', 'You already reviewed this job');
    tx.create(r.review(bookingId), {
      proId: booking.proId,
      customerName: booking.customerName.split(' ')[0],
      rating,
      text,
      serviceName: booking.serviceName,
      createdAt: ts(ctx.now()),
    });
    tx.update(r.booking(bookingId), { reviewed: true, updatedAt: ts(ctx.now()) });
    tx.update(r.pro(booking.proId), { ratingSum: FieldValue.increment(rating), ratingCount: FieldValue.increment(1) });
  });
  return { ok: true };
}

/**
 * Busy times for a pro over the booking horizon, for the app's slot picker.
 * Customers cannot read other people's bookings, so this returns only time
 * ranges: no names, prices or ids.
 */
export async function proSchedule(ctx: Ctx, input: Record<string, unknown>) {
  const proId = str(input.proId, 'proId');
  const now = ctx.now();
  const until = new Date(now.getTime() + 8 * 86_400_000);
  const snap = await ctx.db
    .collection('bookings')
    .where('proId', '==', proId)
    .where('start', '>=', ts(new Date(now.getTime() - 86_400_000)))
    .where('start', '<', ts(until))
    .get();
  const busy = snap.docs
    .map((d) => d.data() as BookingDoc)
    .filter((b) => ['pendingPayment', 'requested', 'accepted'].includes(b.status))
    .map((b) => ({ start: b.start.toDate().toISOString(), end: b.end.toDate().toISOString() }));
  return { busy };
}
