import 'package:flutter_test/flutter_test.dart';
import 'package:handy/src/domain/booking_rules.dart';
import 'package:handy/src/domain/models.dart';
import 'package:handy/src/domain/money.dart';

Booking booking({BookingStatus status = BookingStatus.accepted, required DateTime start}) => Booking(
  id: 'b1',
  customerId: 'c1',
  customerName: 'Dana Whitfield',
  proId: 'p1',
  proName: 'Rosa Delgado',
  serviceId: 's1',
  serviceName: 'Standard clean',
  timeZone: 'America/Chicago',
  start: start,
  end: start.add(const Duration(hours: 2)),
  price: const Cents(12000),
  status: status,
  createdAt: DateTime.utc(2026, 12, 1),
);

void main() {
  final start = DateTime.utc(2026, 12, 10, 15);

  group('cancellation policy', () {
    test('free when the customer cancels 24 hours or more ahead', () {
      final q = quoteCancellation(
        booking: booking(start: start),
        by: Role.customer,
        now: start.subtract(const Duration(hours: 24)),
      );
      expect(q.isFree, isTrue);
      expect(q.fee, Cents.zero);
    });

    test('25% fee when the customer cancels late', () {
      final q = quoteCancellation(
        booking: booking(start: start),
        by: Role.customer,
        now: start.subtract(const Duration(hours: 23, minutes: 59)),
      );
      expect(q.kind, CancellationKind.chargeLateFee);
      expect(q.fee, const Cents(3000));
    });

    test('always free when the pro cancels or has not accepted yet', () {
      final late = start.subtract(const Duration(hours: 1));
      expect(
        quoteCancellation(
          booking: booking(start: start),
          by: Role.pro,
          now: late,
        ).isFree,
        isTrue,
      );
      expect(
        quoteCancellation(
          booking: booking(start: start, status: BookingStatus.requested),
          by: Role.customer,
          now: late,
        ).isFree,
        isTrue,
      );
    });
  });

  group('booking transitions', () {
    test('finished bookings cannot move', () {
      for (final s in BookingStatus.values.where((s) => s.isFinal)) {
        expect(BookingStatus.values.where((to) => canMove(s, to)), isEmpty, reason: s.name);
      }
    });

    test('a pro can complete only an accepted job that has started', () {
      expect(canComplete(booking(start: start), start.subtract(const Duration(minutes: 1))), isFalse);
      expect(canComplete(booking(start: start), start), isTrue);
      expect(canComplete(booking(start: start, status: BookingStatus.requested), start), isFalse);
    });
  });

  group('money', () {
    test('platform fee and earnings add up to the price, in whole cents', () {
      for (final cents in [1, 99, 12000, 12345, 9999]) {
        final price = Cents(cents);
        expect(platformFee(price) + proEarnings(price), price);
      }
      expect(platformFee(const Cents(12345)), const Cents(1235));
    });

    test('formats US dollars', () {
      expect(const Cents(12000).format(), r'$120.00');
      expect(const Cents(12000).format(showCents: false), r'$120');
    });
  });
}
