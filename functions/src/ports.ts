import type { Firestore } from 'firebase-admin/firestore';

/**
 * The outside world, behind small interfaces. Production uses Stripe and FCM;
 * tests use in-memory fakes. Every Stripe call that moves money takes an
 * idempotency key, so a retried function never charges twice.
 */
export interface Payments {
  createExpressAccount(args: { proId: string; email: string | null; idempotencyKey: string }): Promise<{ accountId: string }>;
  createOnboardingLink(args: { accountId: string; returnUrl: string; refreshUrl: string }): Promise<{ url: string }>;
  /** Authorise (hold) the full price. Funds go to the pro minus the fee when captured. */
  authorize(args: {
    amount: number;
    applicationFee: number;
    destination: string;
    idempotencyKey: string;
    metadata: Record<string, string>;
  }): Promise<{ paymentIntentId: string; clientSecret: string }>;
  /** Capture part or all of a hold. The rest of the hold is released. */
  capture(args: { paymentIntentId: string; amount: number; applicationFee: number; idempotencyKey: string }): Promise<void>;
  /** Release the whole hold. Nothing is charged. */
  release(args: { paymentIntentId: string; idempotencyKey: string }): Promise<void>;
  /** Verifies the signature and returns the event, or throws. */
  parseEvent(rawBody: Buffer, signature: string): PaymentEvent;
}

export interface PaymentEvent {
  id: string;
  type: string;
  /** Connected account the event belongs to (Connect events only). */
  account?: string;
  created: number;
  object: Record<string, unknown>;
}

export interface PushMessage {
  title: string;
  body: string;
  /** Deep-link data, e.g. { bookingId }. */
  data: Record<string, string>;
}

export interface Messenger {
  /** Sends to Firebase Installation IDs; returns the ones FCM no longer knows. */
  send(fids: string[], message: PushMessage): Promise<{ invalidDevices: string[] }>;
}

export interface Ctx {
  db: Firestore;
  payments: Payments;
  messenger: Messenger;
  now: () => Date;
  config: { onboardingReturnUrl: string; onboardingRefreshUrl: string };
}
