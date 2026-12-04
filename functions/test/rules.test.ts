import { readFileSync } from 'node:fs';

import { assertFails, assertSucceeds, initializeTestEnvironment, type RulesTestEnvironment } from '@firebase/rules-unit-testing';
import { deleteDoc, doc, getDoc, getDocs, collection, query, serverTimestamp, setDoc, updateDoc, where } from 'firebase/firestore';
import { afterAll, beforeAll, beforeEach, describe, it } from 'vitest';

/**
 * Security rules, exercised as real signed-in clients against the emulator.
 * Cloud Functions use the Admin SDK and are not subject to these rules; the
 * point here is that no app build, modified or not, can do more than this.
 */

let env: RulesTestEnvironment;

const pro = {
  name: 'Rosa Delgado',
  headline: 'Deep cleans',
  bio: '',
  category: 'cleaning',
  city: 'Austin, TX',
  timeZone: 'America/Chicago',
  services: [{ id: 'standard', name: 'Standard clean', durationMinutes: 120, priceCents: 12000 }],
  weeklyHours: { '1': [{ start: 540, end: 1020 }] },
  timeOff: [],
  ratingSum: 0,
  ratingCount: 0,
  chargesEnabled: false,
  payoutsEnabled: false,
};

const booking = { customerId: 'dana', proId: 'rosa', status: 'accepted', priceCents: 12000, unreadCustomer: 2, unreadPro: 3 };

const as = (uid: string) => env.authenticatedContext(uid).firestore();
const anon = () => env.unauthenticatedContext().firestore();

beforeAll(async () => {
  const [host, port] = (process.env.FIRESTORE_EMULATOR_HOST ?? '127.0.0.1:8080').split(':');
  env = await initializeTestEnvironment({
    projectId: 'demo-handy-rules',
    firestore: { rules: readFileSync(new URL('../../firestore.rules', import.meta.url), 'utf8'), host, port: Number(port) },
  });
});

afterAll(async () => {
  await env.cleanup();
});

beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, 'pros/rosa'), { ...pro, chargesEnabled: true });
    await setDoc(doc(db, 'proPrivate/rosa'), { stripeAccountId: 'acct_rosa' });
    await setDoc(doc(db, 'bookings/b1'), booking);
    await setDoc(doc(db, 'bookings/b1/messages/m1'), { senderId: 'dana', text: 'Hi', sentAt: new Date() });
    await setDoc(doc(db, 'bookings/pending'), { ...booking, status: 'pendingPayment' });
    await setDoc(doc(db, 'reviews/b0'), { proId: 'rosa', rating: 5 });
    await setDoc(doc(db, 'users/dana'), { displayName: 'Dana', role: 'customer' });
  });
});

describe('users and push devices', () => {
  it('each user reads and writes only their own profile, with known fields', async () => {
    await assertSucceeds(getDoc(doc(as('dana'), 'users/dana')));
    await assertFails(getDoc(doc(as('leo'), 'users/dana')));
    await assertSucceeds(setDoc(doc(as('leo'), 'users/leo'), { displayName: 'Leo', role: 'customer' }));
    await assertFails(setDoc(doc(as('leo'), 'users/leo'), { displayName: 'Leo', role: 'admin' }));
    await assertFails(setDoc(doc(as('leo'), 'users/leo'), { displayName: 'Leo', role: 'customer', isStaff: true }));
  });

  it('push devices belong to their user and carry a server timestamp', async () => {
    await assertSucceeds(setDoc(doc(as('dana'), 'users/dana/devices/fid1'), { platform: 'ios', updatedAt: serverTimestamp() }));
    await assertFails(setDoc(doc(as('leo'), 'users/dana/devices/fid2'), { platform: 'ios', updatedAt: serverTimestamp() }));
    await assertFails(getDoc(doc(as('leo'), 'users/dana/devices/fid1')));
  });
});

describe('pro profiles', () => {
  it('are readable by signed-in users only', async () => {
    await assertSucceeds(getDoc(doc(as('dana'), 'pros/rosa')));
    await assertFails(getDoc(doc(anon(), 'pros/rosa')));
  });

  it('can be created by their owner, but not with a rating or Stripe status', async () => {
    await assertSucceeds(setDoc(doc(as('sam'), 'pros/sam'), { ...pro, name: 'Sam Okafor' }));
    await assertFails(setDoc(doc(as('sam'), 'pros/sam2'), pro));
    await assertFails(setDoc(doc(as('kim'), 'pros/kim'), { ...pro, ratingSum: 50, ratingCount: 10 }));
    await assertFails(setDoc(doc(as('kim'), 'pros/kim'), { ...pro, chargesEnabled: true }));
  });

  it('let the owner edit hours and services, never ratings or payment flags', async () => {
    await assertSucceeds(updateDoc(doc(as('rosa'), 'pros/rosa'), { headline: 'Move-out specialist' }));
    await assertFails(updateDoc(doc(as('rosa'), 'pros/rosa'), { ratingSum: 500, ratingCount: 100 }));
    await assertFails(updateDoc(doc(as('rosa'), 'pros/rosa'), { chargesEnabled: false, payoutsEnabled: true }));
    await assertFails(updateDoc(doc(as('dana'), 'pros/rosa'), { headline: 'Hacked' }));
    await assertFails(updateDoc(doc(as('rosa'), 'pros/rosa'), { services: [] }));
  });

  it('keep the Stripe account id and payouts private to the pro', async () => {
    await assertSucceeds(getDoc(doc(as('rosa'), 'proPrivate/rosa')));
    await assertFails(getDoc(doc(as('dana'), 'proPrivate/rosa')));
    await assertFails(setDoc(doc(as('rosa'), 'proPrivate/rosa'), { stripeAccountId: 'acct_other' }));
  });
});

describe('bookings', () => {
  it('are visible only to their customer and pro, including in queries', async () => {
    await assertSucceeds(getDoc(doc(as('dana'), 'bookings/b1')));
    await assertSucceeds(getDoc(doc(as('rosa'), 'bookings/b1')));
    await assertFails(getDoc(doc(as('leo'), 'bookings/b1')));
    await assertSucceeds(getDocs(query(collection(as('dana'), 'bookings'), where('customerId', '==', 'dana'))));
    await assertFails(getDocs(collection(as('dana'), 'bookings')));
  });

  it('cannot be created, deleted, or have money and status changed by any client', async () => {
    await assertFails(setDoc(doc(as('dana'), 'bookings/new'), { ...booking, status: 'requested' }));
    await assertFails(updateDoc(doc(as('rosa'), 'bookings/b1'), { status: 'completed' }));
    await assertFails(updateDoc(doc(as('dana'), 'bookings/b1'), { priceCents: 1 }));
    await assertFails(deleteDoc(doc(as('dana'), 'bookings/b1')));
  });

  it('let each side clear only their own unread counter, only to zero', async () => {
    await assertSucceeds(updateDoc(doc(as('dana'), 'bookings/b1'), { unreadCustomer: 0 }));
    await assertFails(updateDoc(doc(as('dana'), 'bookings/b1'), { unreadPro: 0 }));
    await assertFails(updateDoc(doc(as('rosa'), 'bookings/b1'), { unreadPro: 5 }));
    await assertFails(updateDoc(doc(as('dana'), 'bookings/b1'), { unreadCustomer: 0, status: 'cancelled' }));
  });
});

describe('chat messages', () => {
  const message = (senderId: string, text = 'On my way') => ({ senderId, text, sentAt: serverTimestamp() });

  it('can be read and written only by the two participants, as themselves', async () => {
    await assertSucceeds(getDocs(collection(as('rosa'), 'bookings/b1/messages')));
    await assertFails(getDocs(collection(as('leo'), 'bookings/b1/messages')));
    await assertSucceeds(setDoc(doc(as('rosa'), 'bookings/b1/messages/m2'), message('rosa')));
    await assertFails(setDoc(doc(as('rosa'), 'bookings/b1/messages/m3'), message('dana')));
    await assertFails(setDoc(doc(as('leo'), 'bookings/b1/messages/m4'), message('leo')));
  });

  it('need a real server time, sensible length and no extra fields, and cannot be edited', async () => {
    await assertFails(setDoc(doc(as('dana'), 'bookings/b1/messages/m5'), { senderId: 'dana', text: 'Hi', sentAt: new Date('2020-01-01') }));
    await assertFails(setDoc(doc(as('dana'), 'bookings/b1/messages/m6'), message('dana', '')));
    await assertFails(setDoc(doc(as('dana'), 'bookings/b1/messages/m7'), message('dana', 'x'.repeat(2001))));
    await assertFails(setDoc(doc(as('dana'), 'bookings/b1/messages/m8'), { ...message('dana'), pinned: true }));
    await assertFails(updateDoc(doc(as('dana'), 'bookings/b1/messages/m1'), { text: 'Edited' }));
  });

  it('open only once the card is authorised', async () => {
    await assertFails(setDoc(doc(as('dana'), 'bookings/pending/messages/m9'), message('dana')));
  });
});

describe('server-only collections', () => {
  it('locks and Stripe events are closed to every client', async () => {
    await assertFails(getDoc(doc(as('dana'), 'locks/rosa_1')));
    await assertFails(setDoc(doc(as('dana'), 'locks/rosa_1'), { bookingId: 'x' }));
    await assertFails(getDoc(doc(as('dana'), 'stripeEvents/evt_1')));
  });

  it('reviews are public to signed-in users and written only by functions', async () => {
    await assertSucceeds(getDoc(doc(as('leo'), 'reviews/b0')));
    await assertFails(setDoc(doc(as('dana'), 'reviews/b1'), { proId: 'rosa', rating: 5 }));
  });
});
