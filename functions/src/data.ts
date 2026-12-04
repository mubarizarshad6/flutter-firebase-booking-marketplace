import { HttpsError } from 'firebase-functions/v2/https';
import { Timestamp, type DocumentReference, type Firestore } from 'firebase-admin/firestore';

import type { BookingStatus } from './domain/rules.js';
import type { WeeklyHours } from './domain/slots.js';
import type { Ctx, PushMessage } from './ports.js';

/** Public profile. Readable by any signed-in user; money fields written only here. */
export interface ProDoc {
  name: string;
  headline: string;
  bio: string;
  category: string;
  city: string;
  timeZone: string;
  services: { id: string; name: string; durationMinutes: number; priceCents: number }[];
  weeklyHours: WeeklyHours;
  timeOff: { start: Timestamp; end: Timestamp }[];
  ratingSum: number;
  ratingCount: number;
  chargesEnabled: boolean;
  payoutsEnabled: boolean;
}

/** Functions-only data about a pro. */
export interface ProPrivateDoc {
  stripeAccountId?: string;
}

export interface BookingDoc {
  customerId: string;
  customerName: string;
  proId: string;
  proName: string;
  serviceId: string;
  serviceName: string;
  /** The pro's zone, so messages show local times. */
  timeZone: string;
  start: Timestamp;
  end: Timestamp;
  priceCents: number;
  status: BookingStatus;
  paymentIntentId: string | null;
  lockCells: number[];
  capturedCents: number;
  refundNote: string | null;
  lastMessage: string | null;
  unreadCustomer: number;
  unreadPro: number;
  reviewed: boolean;
  reminderSent: boolean;
  createdAt: Timestamp;
  updatedAt: Timestamp;
}

export const refs = (db: Firestore) => ({
  pro: (id: string) => db.doc(`pros/${id}`) as DocumentReference<ProDoc>,
  proPrivate: (id: string) => db.doc(`proPrivate/${id}`) as DocumentReference<ProPrivateDoc>,
  booking: (id: string) => db.doc(`bookings/${id}`) as DocumentReference<BookingDoc>,
  lock: (proId: string, cell: number) => db.doc(`locks/${proId}_${cell}`),
  user: (id: string) => db.doc(`users/${id}`),
  devices: (uid: string) => db.collection(`users/${uid}/devices`),
  review: (bookingId: string) => db.doc(`reviews/${bookingId}`),
  event: (id: string) => db.doc(`stripeEvents/${id}`),
  payout: (proId: string, payoutId: string) => db.doc(`proPrivate/${proId}/payouts/${payoutId}`),
});

export async function getOrThrow<T>(ref: DocumentReference<T>, what: string): Promise<T> {
  const snap = await ref.get();
  if (!snap.exists) throw new HttpsError('not-found', `${what} not found`);
  return snap.data() as T;
}

/** Deletes the lock cells held by a booking, only if they still belong to it. */
export async function releaseLocks(db: Firestore, booking: Pick<BookingDoc, 'proId' | 'lockCells'>, bookingId: string): Promise<void> {
  const r = refs(db);
  await db.runTransaction(async (tx) => {
    const locks = booking.lockCells.map((c) => r.lock(booking.proId, c));
    const snaps = locks.length ? await tx.getAll(...locks) : [];
    snaps.forEach((s, i) => {
      if (s.exists && s.get('bookingId') === bookingId) tx.delete(locks[i]!);
    });
  });
}

/**
 * Sends a push to every registered device of a user (by Firebase Installation
 * ID) and forgets devices FCM no longer knows. Never throws.
 */
export async function notify(ctx: Ctx, uid: string, message: PushMessage): Promise<void> {
  try {
    const snap = await refs(ctx.db).devices(uid).get();
    const devices = snap.docs.map((d) => d.id);
    if (!devices.length) return;
    const { invalidDevices } = await ctx.messenger.send(devices, message);
    await Promise.all(invalidDevices.map((id) => refs(ctx.db).devices(uid).doc(id).delete()));
  } catch (error) {
    // A failed notification must never fail the booking action that caused it.
    console.warn(JSON.stringify({ message: 'push_failed', uid, error: String(error) }));
  }
}

export const ts = (d: Date) => Timestamp.fromDate(d);
