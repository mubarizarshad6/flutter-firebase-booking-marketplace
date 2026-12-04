import 'package:timezone/timezone.dart' as tz;

import '../../domain/models.dart';
import '../../domain/money.dart';
import '../backend.dart';

/// Fictional pros, customers and history for demo mode. Dates are relative to
/// "now", so the demo always has an upcoming job, a pending request and a
/// finished job to review.
class DemoSeed {
  DemoSeed(this.now);

  final DateTime now;

  static const customerId = 'cust-dana';
  static const customerName = 'Dana Whitfield';
  static const proId = 'pro-rosa';

  static WeeklyHours _hours(List<int> days, int from, int to) => {
    for (final d in days) d: [TimeRange(from * 60, to * 60)],
  };

  final pros = <Pro>[
    Pro(
      id: proId,
      name: 'Rosa Delgado',
      headline: 'Deep cleans, move-outs and recurring homes',
      bio:
          'Eight years cleaning homes around Austin. I bring my own supplies, '
          'fragrance-free on request, and I send before-and-after photos for move-outs.',
      category: Category.cleaning,
      city: 'Austin, TX',
      timeZone: 'America/Chicago',
      services: const [
        Service(id: 'standard', name: 'Standard clean', durationMinutes: 120, price: Cents(12000)),
        Service(id: 'deep', name: 'Deep clean', durationMinutes: 240, price: Cents(24000)),
        Service(id: 'moveout', name: 'Move-out clean', durationMinutes: 300, price: Cents(32000)),
      ],
      weeklyHours: _hours([1, 2, 3, 4, 5, 6], 8, 18),
      ratingSum: 231,
      ratingCount: 47,
      chargesEnabled: true,
      payoutsEnabled: true,
    ),
    Pro(
      id: 'pro-marcus',
      name: 'Marcus Bell',
      headline: 'TV mounting, furniture assembly, small repairs',
      bio:
          'Licensed and insured. I mount TVs on drywall, brick and stone, assemble anything flat-packed, '
          'and fix the small jobs that pile up.',
      category: Category.handyman,
      city: 'Austin, TX',
      timeZone: 'America/Chicago',
      services: const [
        Service(id: 'repair', name: 'Small repair', durationMinutes: 60, price: Cents(8500)),
        Service(id: 'tv', name: 'TV mounting', durationMinutes: 90, price: Cents(14000)),
        Service(id: 'assembly', name: 'Furniture assembly', durationMinutes: 120, price: Cents(16000)),
      ],
      weeklyHours: _hours([1, 2, 3, 4, 5], 9, 17),
      ratingSum: 149,
      ratingCount: 31,
      chargesEnabled: true,
      payoutsEnabled: true,
    ),
    Pro(
      id: 'pro-priya',
      name: 'Priya Shah',
      headline: 'Walks and drop-ins for dogs of every size',
      bio:
          'Pet first aid certified. Small groups only, never more than two dogs at once, '
          'with a photo update after every walk.',
      category: Category.dogWalking,
      city: 'Austin, TX',
      timeZone: 'America/Chicago',
      services: const [
        Service(id: 'walk30', name: '30-minute walk', durationMinutes: 30, price: Cents(2500)),
        Service(id: 'walk60', name: 'Hour-long adventure', durationMinutes: 60, price: Cents(4000)),
      ],
      weeklyHours: _hours([1, 2, 3, 4, 5, 6, 7], 7, 19),
      ratingSum: 90,
      ratingCount: 18,
      chargesEnabled: true,
      payoutsEnabled: true,
    ),
    Pro(
      id: 'pro-tom',
      name: 'Tom Okoye',
      headline: 'Plumbing fixtures and drywall',
      bio: 'Faucets, toilets, garbage disposals and drywall patches. Clean work, clear quotes.',
      category: Category.handyman,
      city: 'Round Rock, TX',
      timeZone: 'America/Chicago',
      services: const [
        Service(id: 'fixture', name: 'Fixture swap', durationMinutes: 60, price: Cents(9500)),
        Service(id: 'drywall', name: 'Drywall patch', durationMinutes: 120, price: Cents(15000)),
      ],
      weeklyHours: _hours([2, 3, 4, 5, 6], 10, 18),
      ratingSum: 103,
      ratingCount: 22,
      chargesEnabled: true,
      payoutsEnabled: true,
    ),
    Pro(
      id: 'pro-ana',
      name: 'Ana Kowalski',
      headline: 'Weekday cleans for busy households',
      bio: 'Reliable weekday cleaning. Same cleaner every visit.',
      category: Category.cleaning,
      city: 'Pflugerville, TX',
      timeZone: 'America/Chicago',
      services: const [
        Service(id: 'standard', name: 'Standard clean', durationMinutes: 120, price: Cents(11000)),
        Service(id: 'deep', name: 'Deep clean', durationMinutes: 240, price: Cents(22000)),
      ],
      weeklyHours: _hours([1, 2, 3, 4, 5], 9, 15),
      ratingSum: 59,
      ratingCount: 12,
      chargesEnabled: true,
      payoutsEnabled: true,
    ),
    Pro(
      id: 'pro-jess',
      name: 'Jess Moreno',
      headline: 'Puppy visits and midday walks',
      bio: 'Puppy potty breaks, feeding and play while you are at work.',
      category: Category.dogWalking,
      city: 'Austin, TX',
      timeZone: 'America/Chicago',
      services: const [
        Service(id: 'walk30', name: '30-minute walk', durationMinutes: 30, price: Cents(2200)),
        Service(id: 'puppy', name: 'Puppy visit', durationMinutes: 30, price: Cents(2800)),
      ],
      weeklyHours: _hours([1, 2, 3, 4, 5], 10, 16),
      ratingSum: 41,
      ratingCount: 9,
      chargesEnabled: true,
      payoutsEnabled: true,
    ),
  ];

  /// [daysFromNow] days ahead (negative for the past) at [hour]:00 local in Chicago.
  DateTime _at(int daysFromNow, int hour) {
    final chicago = tz.getLocation('America/Chicago');
    final today = tz.TZDateTime.from(now, chicago);
    return tz.TZDateTime(chicago, today.year, today.month, today.day + daysFromNow, hour).toUtc();
  }

  Booking _booking(
    String id, {
    required String customerId,
    required String customerName,
    required Pro pro,
    required String serviceId,
    required DateTime start,
    required BookingStatus status,
    Cents captured = Cents.zero,
    String? lastMessage,
    int unreadCustomer = 0,
    int unreadPro = 0,
    bool reviewed = false,
  }) {
    final s = pro.service(serviceId)!;
    return Booking(
      id: id,
      customerId: customerId,
      customerName: customerName,
      proId: pro.id,
      proName: pro.name,
      serviceId: s.id,
      serviceName: s.name,
      timeZone: pro.timeZone,
      start: start,
      end: start.add(Duration(minutes: s.durationMinutes)),
      price: s.price,
      status: status,
      createdAt: start.subtract(const Duration(days: 3)),
      capturedAmount: captured,
      lastMessage: lastMessage,
      unreadCustomer: unreadCustomer,
      unreadPro: unreadPro,
      reviewed: reviewed,
    );
  }

  late final Pro rosa = pros[0];
  late final Pro marcus = pros[1];

  late final List<Booking> bookings = [
    _booking(
      'bk-tv',
      customerId: customerId,
      customerName: customerName,
      pro: marcus,
      serviceId: 'tv',
      start: _at(2, 10),
      status: BookingStatus.accepted,
      lastMessage: "I'll bring a stud finder and anchors for brick.",
      unreadCustomer: 1,
    ),
    _booking(
      'bk-clean-past',
      customerId: customerId,
      customerName: customerName,
      pro: rosa,
      serviceId: 'standard',
      start: _at(-6, 9),
      status: BookingStatus.completed,
      captured: const Cents(12000),
    ),
    _booking(
      'bk-leo',
      customerId: 'cust-leo',
      customerName: 'Leo Park',
      pro: rosa,
      serviceId: 'deep',
      start: _at(1, 13),
      status: BookingStatus.requested,
    ),
    _booking(
      'bk-maya',
      customerId: 'cust-maya',
      customerName: 'Maya Chen',
      pro: rosa,
      serviceId: 'standard',
      start: _at(3, 9),
      status: BookingStatus.accepted,
      lastMessage: 'Parking is in the driveway, gate code 2210.',
      unreadPro: 1,
    ),
    _booking(
      'bk-sam',
      customerId: 'cust-sam',
      customerName: 'Sam Rivera',
      pro: rosa,
      serviceId: 'moveout',
      start: _at(-2, 9),
      status: BookingStatus.completed,
      captured: const Cents(32000),
      reviewed: true,
    ),
    _booking(
      'bk-jo',
      customerId: 'cust-jo',
      customerName: 'Jo Bennett',
      pro: rosa,
      serviceId: 'standard',
      start: _at(-4, 14),
      status: BookingStatus.completed,
      captured: const Cents(12000),
      reviewed: true,
    ),
  ];

  late final Map<String, List<ChatMessage>> messages = {
    'bk-tv': [
      ChatMessage(
        id: 'm1',
        senderId: customerId,
        text: 'Hi Marcus, the TV is a 65 inch and the wall is brick. Is that okay?',
        sentAt: now.subtract(const Duration(hours: 5)),
      ),
      ChatMessage(
        id: 'm2',
        senderId: marcus.id,
        text: 'No problem at all. Do you want the cables hidden in the wall or in a raceway?',
        sentAt: now.subtract(const Duration(hours: 4, minutes: 40)),
      ),
      ChatMessage(
        id: 'm3',
        senderId: customerId,
        text: 'A raceway is fine, thanks.',
        sentAt: now.subtract(const Duration(hours: 4, minutes: 31)),
      ),
      ChatMessage(
        id: 'm4',
        senderId: marcus.id,
        text: "I'll bring a stud finder and anchors for brick.",
        sentAt: now.subtract(const Duration(minutes: 22)),
      ),
    ],
    'bk-maya': [
      ChatMessage(
        id: 'm5',
        senderId: 'cust-maya',
        text: 'Parking is in the driveway, gate code 2210.',
        sentAt: now.subtract(const Duration(hours: 1)),
      ),
    ],
  };

  late final Map<String, List<Review>> reviews = {
    proId: [
      Review(
        bookingId: 'bk-sam',
        customerName: 'Sam',
        rating: 5,
        text: 'The apartment looked better than when I moved in. Got my full deposit back.',
        serviceName: 'Move-out clean',
        createdAt: now.subtract(const Duration(days: 2)),
      ),
      Review(
        bookingId: 'bk-jo',
        customerName: 'Jo',
        rating: 5,
        text: 'On time, thorough and lovely to deal with.',
        serviceName: 'Standard clean',
        createdAt: now.subtract(const Duration(days: 4)),
      ),
      Review(
        bookingId: 'old-1',
        customerName: 'Chris',
        rating: 4,
        text: 'Great clean. Ran about 15 minutes late but texted ahead.',
        serviceName: 'Deep clean',
        createdAt: now.subtract(const Duration(days: 12)),
      ),
    ],
    'pro-marcus': [
      Review(
        bookingId: 'old-2',
        customerName: 'Nina',
        rating: 5,
        text: 'Mounted a TV on brick and hid every cable. Very tidy.',
        serviceName: 'TV mounting',
        createdAt: now.subtract(const Duration(days: 8)),
      ),
    ],
  };

  late final List<Payout> payouts = [
    Payout(id: 'po_3', amount: const Cents(39600), arrivalDate: now.subtract(const Duration(days: 1)), status: 'paid'),
    Payout(id: 'po_2', amount: const Cents(32400), arrivalDate: now.subtract(const Duration(days: 8)), status: 'paid'),
    Payout(id: 'po_1', amount: const Cents(21600), arrivalDate: now.subtract(const Duration(days: 15)), status: 'paid'),
  ];

  static const customer = AppUser(id: customerId, displayName: customerName, role: Role.customer, email: 'dana@example.com');
  static const proUser = AppUser(id: proId, displayName: 'Rosa Delgado', role: Role.pro, email: 'rosa@example.com');
}
