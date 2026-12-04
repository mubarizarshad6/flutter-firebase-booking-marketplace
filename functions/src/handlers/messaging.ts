import { FieldValue } from 'firebase-admin/firestore';

import { notify, refs, releaseLocks, ts, type BookingDoc } from '../data.js';
import type { Ctx } from '../ports.js';

/**
 * A chat message was written (by a participant, as the security rules require).
 * Bumps the other side's unread count, stores a preview and pushes a notification.
 */
export async function onMessageCreated(ctx: Ctx, bookingId: string, message: { senderId: string; text: string }) {
  const ref = refs(ctx.db).booking(bookingId);
  const booking = (await ref.get()).data();
  if (!booking) return;
  const fromCustomer = message.senderId === booking.customerId;
  if (!fromCustomer && message.senderId !== booking.proId) return;

  const preview = message.text.length > 120 ? `${message.text.slice(0, 117)}...` : message.text;
  await ref.update({
    lastMessage: preview,
    [fromCustomer ? 'unreadPro' : 'unreadCustomer']: FieldValue.increment(1),
    updatedAt: ts(ctx.now()),
  });
  await notify(ctx, fromCustomer ? booking.proId : booking.customerId, {
    title: fromCustomer ? booking.customerName : booking.proName,
    body: preview,
    data: { bookingId, kind: 'message' },
  });
}

/**
 * Runs hourly.
 * - Reminds both sides about accepted jobs starting in about 24 hours (once).
 * - Expires bookings stuck in payment for 30 minutes and frees their time.
 */
export async function hourly(ctx: Ctx) {
  const now = ctx.now();
  const from = new Date(now.getTime() + 23 * 3_600_000);
  const to = new Date(now.getTime() + 25 * 3_600_000);
  const upcoming = await ctx.db
    .collection('bookings')
    .where('status', '==', 'accepted')
    .where('start', '>=', ts(from))
    .where('start', '<', ts(to))
    .get();

  let reminded = 0;
  for (const doc of upcoming.docs) {
    const b = doc.data() as BookingDoc;
    if (b.reminderSent) continue;
    await doc.ref.update({ reminderSent: true });
    const body = `${b.serviceName} is tomorrow. Message each other in Handy if anything changes.`;
    await notify(ctx, b.customerId, { title: `Tomorrow with ${b.proName}`, body, data: { bookingId: doc.id } });
    await notify(ctx, b.proId, { title: `Tomorrow: ${b.customerName}`, body, data: { bookingId: doc.id } });
    reminded++;
  }

  const stale = await ctx.db
    .collection('bookings')
    .where('status', '==', 'pendingPayment')
    .where('createdAt', '<', ts(new Date(now.getTime() - 30 * 60_000)))
    .get();
  for (const doc of stale.docs) {
    const b = doc.data() as BookingDoc;
    if (b.paymentIntentId) await ctx.payments.release({ paymentIntentId: b.paymentIntentId, idempotencyKey: `expire-${doc.id}` });
    await doc.ref.update({ status: 'paymentFailed', refundNote: 'Payment was not completed in time.', updatedAt: ts(now) });
    await releaseLocks(ctx.db, b, doc.id);
  }
  return { reminded, expired: stale.size };
}
