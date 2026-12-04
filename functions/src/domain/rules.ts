/** Server copy of lib/src/domain/booking_rules.dart and money.dart. */

export type BookingStatus = 'pendingPayment' | 'requested' | 'accepted' | 'declined' | 'cancelled' | 'completed' | 'paymentFailed';

export const TRANSITIONS: Record<BookingStatus, BookingStatus[]> = {
  pendingPayment: ['requested', 'paymentFailed', 'cancelled'],
  requested: ['accepted', 'declined', 'cancelled'],
  accepted: ['completed', 'cancelled'],
  declined: [],
  cancelled: [],
  completed: [],
  paymentFailed: [],
};

export const canMove = (from: BookingStatus, to: BookingStatus) => TRANSITIONS[from].includes(to);

export const PLATFORM_FEE_PERCENT = 10;
export const LATE_CANCELLATION_FEE_PERCENT = 25;
export const FREE_CANCELLATION_MS = 24 * 3_600_000;

/** Percentage of an amount in cents, rounded half up. */
export const percent = (cents: number, pct: number) => Math.floor((cents * pct + 50) / 100);
export const platformFee = (cents: number) => percent(cents, PLATFORM_FEE_PERCENT);

export type CancellationQuote = { kind: 'releaseHold'; fee: 0 } | { kind: 'chargeLateFee'; fee: number };

export function quoteCancellation(args: { status: BookingStatus; start: Date; price: number; by: 'customer' | 'pro'; now: Date }): CancellationQuote {
  if (args.by === 'pro' || args.status === 'requested') return { kind: 'releaseHold', fee: 0 };
  if (args.start.getTime() - args.now.getTime() >= FREE_CANCELLATION_MS) return { kind: 'releaseHold', fee: 0 };
  return { kind: 'chargeLateFee', fee: percent(args.price, LATE_CANCELLATION_FEE_PERCENT) };
}
