import { getMessaging } from 'firebase-admin/messaging';
import Stripe from 'stripe';

import type { Messenger, PaymentEvent, Payments } from './ports.js';

/** Stripe Connect with destination charges and manual capture (authorise now, charge on completion). */
export function stripePayments(secretKey: string, webhookSecret: string): Payments {
  const stripe = new Stripe(secretKey, { maxNetworkRetries: 2 });

  return {
    async createExpressAccount({ proId, email, idempotencyKey }) {
      const account = await stripe.accounts.create(
        {
          type: 'express',
          email: email ?? undefined,
          metadata: { proId },
          capabilities: { card_payments: { requested: true }, transfers: { requested: true } },
        },
        { idempotencyKey },
      );
      return { accountId: account.id };
    },

    async createOnboardingLink({ accountId, returnUrl, refreshUrl }) {
      const link = await stripe.accountLinks.create({ account: accountId, type: 'account_onboarding', return_url: returnUrl, refresh_url: refreshUrl });
      return { url: link.url };
    },

    async authorize({ amount, applicationFee, destination, idempotencyKey, metadata }) {
      const pi = await stripe.paymentIntents.create(
        {
          amount,
          currency: 'usd',
          capture_method: 'manual',
          application_fee_amount: applicationFee,
          transfer_data: { destination },
          automatic_payment_methods: { enabled: true },
          metadata,
        },
        { idempotencyKey },
      );
      if (!pi.client_secret) throw new Error('PaymentIntent has no client secret');
      return { paymentIntentId: pi.id, clientSecret: pi.client_secret };
    },

    async capture({ paymentIntentId, amount, applicationFee, idempotencyKey }) {
      await stripe.paymentIntents.capture(paymentIntentId, { amount_to_capture: amount, application_fee_amount: applicationFee }, { idempotencyKey });
    },

    async release({ paymentIntentId, idempotencyKey }) {
      try {
        await stripe.paymentIntents.cancel(paymentIntentId, {}, { idempotencyKey });
      } catch (error) {
        // Already cancelled (or never authorised): the hold is gone either way.
        const code = (error as { code?: string }).code;
        if (code !== 'payment_intent_unexpected_state') throw error;
      }
    },

    parseEvent(rawBody: Buffer, signature: string): PaymentEvent {
      const event = stripe.webhooks.constructEvent(rawBody, signature, webhookSecret);
      return {
        id: event.id,
        type: event.type,
        account: event.account ?? undefined,
        created: event.created,
        object: event.data.object as unknown as Record<string, unknown>,
      };
    },
  };
}

// Only errors that mean the device is gone. A malformed message must never cause valid devices to be forgotten.
const UNKNOWN_DEVICE_CODES = new Set(['messaging/registration-token-not-registered', 'messaging/invalid-registration-token']);

export const fcmMessenger: Messenger = {
  async send(fids, message) {
    const result = await getMessaging().sendEachForMulticast({
      fids,
      notification: { title: message.title, body: message.body },
      data: message.data,
      apns: { payload: { aps: { sound: 'default' } } },
      android: { priority: 'high' },
    });
    const invalidDevices = result.responses.flatMap((r, i) => (!r.success && r.error && UNKNOWN_DEVICE_CODES.has(r.error.code) ? [fids[i]!] : []));
    return { invalidDevices };
  },
};
