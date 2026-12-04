import 'models.dart';
import 'money.dart';

/// Who may move a booking where. The Cloud Functions enforce the same table.
const transitions = <BookingStatus, Set<BookingStatus>>{
  BookingStatus.pendingPayment: {BookingStatus.requested, BookingStatus.paymentFailed, BookingStatus.cancelled},
  BookingStatus.requested: {BookingStatus.accepted, BookingStatus.declined, BookingStatus.cancelled},
  BookingStatus.accepted: {BookingStatus.completed, BookingStatus.cancelled},
};

bool canMove(BookingStatus from, BookingStatus to) => transitions[from]?.contains(to) ?? false;

/// Free cancellation until this long before the start.
const freeCancellationWindow = Duration(hours: 24);

/// Share of the price charged when a customer cancels late.
const lateCancellationFeePercent = 25;

enum CancellationKind {
  /// Release the card hold. Nothing is charged.
  releaseHold,

  /// Capture part of the hold as a late-cancellation fee, release the rest.
  chargeLateFee,
}

class CancellationQuote {
  const CancellationQuote(this.kind, this.fee);

  final CancellationKind kind;
  final Cents fee;

  bool get isFree => kind == CancellationKind.releaseHold;
}

/// What cancelling costs right now. A pro cancelling never costs the customer.
CancellationQuote quoteCancellation({required Booking booking, required Role by, required DateTime now}) {
  if (by == Role.pro || booking.status == BookingStatus.requested) {
    return const CancellationQuote(CancellationKind.releaseHold, Cents.zero);
  }
  final notice = booking.start.difference(now.toUtc());
  if (notice >= freeCancellationWindow) return const CancellationQuote(CancellationKind.releaseHold, Cents.zero);
  return CancellationQuote(CancellationKind.chargeLateFee, booking.price.percent(lateCancellationFeePercent));
}

/// A pro may mark the job done from its start time on.
bool canComplete(Booking booking, DateTime now) =>
    booking.status == BookingStatus.accepted && !now.toUtc().isBefore(booking.start);
