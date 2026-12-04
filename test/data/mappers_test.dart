import 'package:flutter_test/flutter_test.dart';
import 'package:handy/src/data/firebase/mappers.dart';
import 'package:handy/src/domain/models.dart';
import 'package:handy/src/domain/money.dart';

/// Stands in for a Firestore Timestamp (anything with toDate()).
class FakeTimestamp {
  FakeTimestamp(this.value);
  final DateTime value;
  DateTime toDate() => value;
}

void main() {
  test('maps a pro document, including object-shaped working hours', () {
    final pro = proFromDoc('rosa', {
      'name': 'Rosa Delgado',
      'headline': 'Deep cleans',
      'category': 'cleaning',
      'city': 'Austin, TX',
      'timeZone': 'America/Chicago',
      'services': [
        {'id': 'standard', 'name': 'Standard clean', 'durationMinutes': 120, 'priceCents': 12000},
      ],
      'weeklyHours': {
        '1': [
          {'start': 540, 'end': 1020},
        ],
      },
      'timeOff': [
        {'start': FakeTimestamp(DateTime.utc(2026, 12, 24)), 'end': FakeTimestamp(DateTime.utc(2026, 12, 26))},
      ],
      'ratingSum': 231,
      'ratingCount': 47,
      'chargesEnabled': true,
      'payoutsEnabled': false,
    });

    expect(pro.services.single.price, const Cents(12000));
    expect(pro.weeklyHours[1]!.single.startMinute, 540);
    expect(pro.timeOff.single.start, DateTime.utc(2026, 12, 24));
    expect(pro.rating, closeTo(4.91, 0.01));
    expect(pro.bookable, isTrue);
    expect(pro.payoutsEnabled, isFalse);
  });

  test('maps a booking document with server timestamps and defaults', () {
    final b = bookingFromDoc('b1', {
      'customerId': 'dana',
      'proId': 'rosa',
      'serviceId': 'standard',
      'serviceName': 'Standard clean',
      'timeZone': 'America/Chicago',
      'start': FakeTimestamp(DateTime.utc(2026, 12, 7, 15)),
      'end': FakeTimestamp(DateTime.utc(2026, 12, 7, 17)),
      'priceCents': 12000,
      'status': 'accepted',
      'createdAt': FakeTimestamp(DateTime.utc(2026, 12, 4)),
      'unreadCustomer': 2,
    });

    expect(b.status, BookingStatus.accepted);
    expect(b.start, DateTime.utc(2026, 12, 7, 15));
    expect(b.unreadFor(Role.customer), 2);
    expect(b.capturedAmount, Cents.zero);
    expect(b.customerName, 'Customer');
  });

  test('a message written locally has a time before the server sets one', () {
    final m = messageFromDoc('m1', {'senderId': 'dana', 'text': 'Hi', 'sentAt': null});
    expect(m.sentAt.isUtc, isTrue);
  });
}
