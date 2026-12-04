import 'money.dart';

enum Category {
  cleaning('Cleaning'),
  handyman('Handyman'),
  dogWalking('Dog walking');

  const Category(this.label);
  final String label;

  static Category parse(String value) => Category.values.firstWhere((c) => c.name == value);
}

class Service {
  const Service({required this.id, required this.name, required this.durationMinutes, required this.price});

  final String id;
  final String name;
  final int durationMinutes;
  final Cents price;

  factory Service.fromJson(Map<String, Object?> json) => Service(
        id: json['id']! as String,
        name: json['name']! as String,
        durationMinutes: (json['durationMinutes']! as num).toInt(),
        price: Cents((json['priceCents']! as num).toInt()),
      );

  Map<String, Object?> toJson() => {'id': id, 'name': name, 'durationMinutes': durationMinutes, 'priceCents': price.value};
}

/// Minutes after local midnight, e.g. 9:30 is 570.
class TimeRange {
  const TimeRange(this.startMinute, this.endMinute) : assert(endMinute > startMinute);

  final int startMinute;
  final int endMinute;

  /// Stored as a map: Firestore does not allow arrays inside arrays.
  factory TimeRange.fromJson(Map<String, Object?> json) => TimeRange((json['start']! as num).toInt(), (json['end']! as num).toInt());
  Map<String, int> toJson() => {'start': startMinute, 'end': endMinute};
}

/// Working hours per ISO weekday (1 = Monday ... 7 = Sunday) in the pro's own time zone.
typedef WeeklyHours = Map<int, List<TimeRange>>;

WeeklyHours weeklyHoursFromJson(Map<String, Object?> json) => {
      for (final entry in json.entries)
        int.parse(entry.key): [for (final r in entry.value! as List<Object?>) TimeRange.fromJson((r! as Map).cast<String, Object?>())],
    };

Map<String, Object?> weeklyHoursToJson(WeeklyHours hours) => {
      for (final entry in hours.entries) '${entry.key}': [for (final r in entry.value) r.toJson()],
    };

/// A half-open UTC interval [start, end).
class Interval {
  const Interval(this.start, this.end);

  final DateTime start;
  final DateTime end;

  bool overlaps(Interval other) => start.isBefore(other.end) && other.start.isBefore(end);
}

class Pro {
  const Pro({
    required this.id,
    required this.name,
    required this.headline,
    required this.bio,
    required this.category,
    required this.city,
    required this.timeZone,
    required this.services,
    required this.weeklyHours,
    required this.ratingSum,
    required this.ratingCount,
    required this.chargesEnabled,
    required this.payoutsEnabled,
    this.timeOff = const [],
  });

  final String id;
  final String name;
  final String headline;
  final String bio;
  final Category category;
  final String city;

  /// IANA zone, e.g. "America/Chicago". Availability is defined in this zone.
  final String timeZone;
  final List<Service> services;
  final WeeklyHours weeklyHours;
  final List<Interval> timeOff;
  final int ratingSum;
  final int ratingCount;

  /// Mirrored from the pro's Stripe Connect account by the webhook.
  final bool chargesEnabled;
  final bool payoutsEnabled;

  double? get rating => ratingCount == 0 ? null : ratingSum / ratingCount;

  /// Bookable means Stripe can take payments for this pro.
  bool get bookable => chargesEnabled && services.isNotEmpty;

  Cents get fromPrice => services.map((s) => s.price).reduce((a, b) => a.value <= b.value ? a : b);

  String get initials => name.split(' ').where((p) => p.isNotEmpty).take(2).map((p) => p[0]).join();

  Service? service(String id) {
    for (final s in services) {
      if (s.id == id) return s;
    }
    return null;
  }

  Pro copyWith({bool? chargesEnabled, bool? payoutsEnabled, int? ratingSum, int? ratingCount}) => Pro(
        id: id,
        name: name,
        headline: headline,
        bio: bio,
        category: category,
        city: city,
        timeZone: timeZone,
        services: services,
        weeklyHours: weeklyHours,
        timeOff: timeOff,
        ratingSum: ratingSum ?? this.ratingSum,
        ratingCount: ratingCount ?? this.ratingCount,
        chargesEnabled: chargesEnabled ?? this.chargesEnabled,
        payoutsEnabled: payoutsEnabled ?? this.payoutsEnabled,
      );
}

/// The life of a booking. Only Cloud Functions (and the demo backend) move it.
enum BookingStatus {
  /// Created, card authorisation in progress.
  pendingPayment,

  /// Card authorised (funds held), waiting for the pro.
  requested,
  accepted,
  declined,
  cancelled,
  completed,
  paymentFailed;

  bool get isOpen => this == requested || this == accepted;
  bool get isFinal => this == declined || this == cancelled || this == completed || this == paymentFailed;

  static BookingStatus parse(String value) => BookingStatus.values.firstWhere((s) => s.name == value);
}

enum Role { customer, pro }

class Booking {
  const Booking({
    required this.id,
    required this.customerId,
    required this.customerName,
    required this.proId,
    required this.proName,
    required this.serviceId,
    required this.serviceName,
    required this.timeZone,
    required this.start,
    required this.end,
    required this.price,
    required this.status,
    required this.createdAt,
    this.capturedAmount = Cents.zero,
    this.refundNote,
    this.lastMessage,
    this.unreadCustomer = 0,
    this.unreadPro = 0,
    this.reviewed = false,
  });

  final String id;
  final String customerId;
  final String customerName;
  final String proId;
  final String proName;
  final String serviceId;
  final String serviceName;

  /// The pro's zone: times are shown where the job happens.
  final String timeZone;
  final DateTime start;
  final DateTime end;
  final Cents price;
  final BookingStatus status;
  final DateTime createdAt;

  /// What was actually charged: full price on completion, a fee on late cancellation.
  final Cents capturedAmount;
  final String? refundNote;
  final String? lastMessage;
  final int unreadCustomer;
  final int unreadPro;
  final bool reviewed;

  Interval get interval => Interval(start, end);

  int unreadFor(Role role) => role == Role.customer ? unreadCustomer : unreadPro;

  String otherPartyName(Role role) => role == Role.customer ? proName : customerName;
}

class ChatMessage {
  const ChatMessage({required this.id, required this.senderId, required this.text, required this.sentAt});

  final String id;
  final String senderId;
  final String text;
  final DateTime sentAt;
}

class Payout {
  const Payout({required this.id, required this.amount, required this.arrivalDate, required this.status});

  final String id;
  final Cents amount;
  final DateTime arrivalDate;
  final String status;
}
