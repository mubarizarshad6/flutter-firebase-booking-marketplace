import '../../domain/models.dart';
import '../../domain/money.dart';
import '../backend.dart';

/// Firestore documents to domain models. Pure functions over maps, so they are
/// unit tested without Firebase. Timestamps arrive as anything with toDate().
DateTime _date(Object? value) {
  if (value is DateTime) return value.toUtc();
  if (value == null) return DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
  return ((value as dynamic).toDate() as DateTime).toUtc();
}

int _int(Object? v) => (v as num?)?.toInt() ?? 0;

Pro proFromDoc(String id, Map<String, Object?> d) => Pro(
      id: id,
      name: d['name']! as String,
      headline: (d['headline'] as String?) ?? '',
      bio: (d['bio'] as String?) ?? '',
      category: Category.parse(d['category']! as String),
      city: (d['city'] as String?) ?? '',
      timeZone: d['timeZone']! as String,
      services: [for (final s in (d['services'] as List? ?? const [])) Service.fromJson((s as Map).cast<String, Object?>())],
      weeklyHours: weeklyHoursFromJson(((d['weeklyHours'] as Map?) ?? const {}).cast<String, Object?>()),
      timeOff: [
        for (final t in (d['timeOff'] as List? ?? const []))
          Interval(_date((t as Map)['start']), _date(t['end'])),
      ],
      ratingSum: _int(d['ratingSum']),
      ratingCount: _int(d['ratingCount']),
      chargesEnabled: d['chargesEnabled'] == true,
      payoutsEnabled: d['payoutsEnabled'] == true,
    );

Booking bookingFromDoc(String id, Map<String, Object?> d) => Booking(
      id: id,
      customerId: d['customerId']! as String,
      customerName: (d['customerName'] as String?) ?? 'Customer',
      proId: d['proId']! as String,
      proName: (d['proName'] as String?) ?? 'Pro',
      serviceId: d['serviceId']! as String,
      serviceName: (d['serviceName'] as String?) ?? '',
      timeZone: (d['timeZone'] as String?) ?? 'UTC',
      start: _date(d['start']),
      end: _date(d['end']),
      price: Cents(_int(d['priceCents'])),
      status: BookingStatus.parse(d['status']! as String),
      createdAt: _date(d['createdAt']),
      capturedAmount: Cents(_int(d['capturedCents'])),
      refundNote: d['refundNote'] as String?,
      lastMessage: d['lastMessage'] as String?,
      unreadCustomer: _int(d['unreadCustomer']),
      unreadPro: _int(d['unreadPro']),
      reviewed: d['reviewed'] == true,
    );

ChatMessage messageFromDoc(String id, Map<String, Object?> d) => ChatMessage(
      id: id,
      senderId: d['senderId']! as String,
      text: d['text']! as String,
      // A message just written locally has no server time yet.
      sentAt: d['sentAt'] == null ? DateTime.now().toUtc() : _date(d['sentAt']),
    );

Review reviewFromDoc(String id, Map<String, Object?> d) => Review(
      bookingId: id,
      customerName: (d['customerName'] as String?) ?? 'Customer',
      rating: _int(d['rating']),
      text: (d['text'] as String?) ?? '',
      serviceName: (d['serviceName'] as String?) ?? '',
      createdAt: _date(d['createdAt']),
    );

Payout payoutFromDoc(String id, Map<String, Object?> d) => Payout(
      id: id,
      amount: Cents(_int(d['amountCents'])),
      arrivalDate: _date(d['arrivalDate']),
      status: (d['status'] as String?) ?? 'pending',
    );
