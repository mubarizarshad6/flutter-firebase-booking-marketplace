import 'dart:async';

import '../../domain/booking_rules.dart';
import '../../domain/models.dart';
import '../../domain/money.dart';
import '../../domain/slot_engine.dart';
import '../backend.dart';
import 'demo_seed.dart';

/// In-memory backend for demo mode and tests. It applies the same rules as the
/// Cloud Functions (slot validity, overlap protection, idempotency, booking
/// transitions, cancellation fees) so the demo behaves like production.
class DemoBackend implements Backend {
  DemoBackend({DateTime Function()? clock, this.latency = const Duration(milliseconds: 350), this.autoReplies = true})
    : _clock = clock ?? DateTime.now {
    final seed = DemoSeed(_clock().toUtc());
    _pros = {for (final p in seed.pros) p.id: p};
    _bookings = {for (final b in seed.bookings) b.id: b};
    _messages = seed.messages;
    _reviews = seed.reviews;
    _payouts = seed.payouts;
  }

  final DateTime Function() _clock;
  final Duration latency;

  /// Other demo pros accept requests and answer messages on their own, so one
  /// person can try the whole flow. Rosa never does: switch roles to act as her.
  final bool autoReplies;

  late Map<String, Pro> _pros;
  late Map<String, Booking> _bookings;
  late Map<String, List<ChatMessage>> _messages;
  late Map<String, List<Review>> _reviews;
  late List<Payout> _payouts;
  final _idempotency = <String, String>{};
  AppUser? _user = DemoSeed.customer;
  var _ids = 0;

  final _changes = StreamController<void>.broadcast();
  final _notices = StreamController<Notice>.broadcast();

  @override
  bool get isDemo => true;

  DateTime get _now => _clock().toUtc();

  void _changed() => _changes.add(null);

  Stream<T> _watch<T>(T Function() read) async* {
    yield read();
    await for (final _ in _changes.stream) {
      yield read();
    }
  }

  Future<void> _wait() => latency == Duration.zero ? Future.value() : Future.delayed(latency);

  AppUser get _me {
    final user = _user;
    if (user == null) throw const BackendException('Sign in first');
    return user;
  }

  // ------------------------------------------------------------------ session

  @override
  Stream<AppUser?> watchUser() => _watch(() => _user);

  /// Demo only: act as the customer (Dana) or the pro (Rosa).
  void switchRole(Role role) {
    _user = role == Role.customer ? DemoSeed.customer : DemoSeed.proUser;
    _changed();
  }

  @override
  Future<void> signOut() async {
    _user = null;
    _changed();
  }

  // ------------------------------------------------------------------ pros

  @override
  Stream<List<Pro>> watchPros() => _watch(() => _pros.values.toList());

  @override
  Stream<Pro?> watchPro(String proId) => _watch(() => _pros[proId]);

  @override
  Stream<List<Review>> watchReviews(String proId) =>
      _watch(() => [...?_reviews[proId]]..sort((a, b) => b.createdAt.compareTo(a.createdAt)));

  List<Interval> _busy(String proId) => _bookings.values
      .where((b) => b.proId == proId && (b.status == BookingStatus.pendingPayment || b.status.isOpen))
      .map((b) => b.interval)
      .toList();

  @override
  Future<List<Interval>> busyTimes(String proId) async {
    await _wait();
    return _busy(proId);
  }

  // ------------------------------------------------------------------ bookings

  @override
  Stream<List<Booking>> watchMyBookings(AppUser user) => _watch(() {
    final mine = _bookings.values.where((b) => user.role == Role.customer ? b.customerId == user.id : b.proId == user.id).toList();
    return mine..sort((a, b) => a.start.compareTo(b.start));
  });

  @override
  Stream<Booking?> watchBooking(String bookingId) => _watch(() => _bookings[bookingId]);

  @override
  Future<Checkout> createBooking({
    required String proId,
    required String serviceId,
    required DateTime start,
    required String idempotencyKey,
  }) async {
    await _wait();
    final me = _me;
    final replay = _idempotency['${me.id}:$idempotencyKey'];
    if (replay != null) return Checkout(bookingId: replay, clientSecret: 'demo_secret_$replay');

    final pro = _pros[proId];
    final service = pro?.service(serviceId);
    if (pro == null || service == null) throw const BackendException('Service not found');
    if (!pro.bookable) throw const BackendException('This pro cannot take bookings yet');
    if (proId == me.id) throw const BackendException('You cannot book yourself');

    final valid = availableSlots(
      weeklyHours: pro.weeklyHours,
      timeZone: pro.timeZone,
      durationMinutes: service.durationMinutes,
      now: _now,
      busy: pro.timeOff,
    ).contains(start.toUtc());
    if (!valid) throw const BackendException('That time is not available');

    final end = start.toUtc().add(Duration(minutes: service.durationMinutes));
    final cells = lockCells(start, end).toSet();
    final taken = _busy(proId).any((b) => lockCells(b.start, b.end).any(cells.contains));
    if (taken) throw const BackendException('Someone just booked that time. Pick another slot.', code: 'already-exists');

    final id = 'bk-${++_ids}-${start.millisecondsSinceEpoch}';
    _bookings[id] = Booking(
      id: id,
      customerId: me.id,
      customerName: me.displayName,
      proId: pro.id,
      proName: pro.name,
      serviceId: service.id,
      serviceName: service.name,
      timeZone: pro.timeZone,
      start: start.toUtc(),
      end: end,
      price: service.price,
      status: BookingStatus.pendingPayment,
      createdAt: _now,
    );
    _idempotency['${me.id}:$idempotencyKey'] = id;
    _changed();
    return Checkout(bookingId: id, clientSecret: 'demo_secret_$id');
  }

  /// What the Stripe webhook does in production once the card is authorised.
  Future<void> confirmAuthorization(String bookingId) async {
    await _wait();
    final b = _bookings[bookingId];
    if (b == null || !canMove(b.status, BookingStatus.requested)) return;
    _set(b, status: BookingStatus.requested);
    if (autoReplies && b.proId != DemoSeed.proId) {
      Timer(const Duration(seconds: 3), () {
        final current = _bookings[bookingId];
        if (current?.status != BookingStatus.requested) return;
        _set(current!, status: BookingStatus.accepted);
        _notices.add(Notice(title: '${current.proName} accepted your booking', body: current.serviceName, bookingId: bookingId));
      });
    }
  }

  void _set(
    Booking b, {
    BookingStatus? status,
    Cents? captured,
    String? refundNote,
    String? lastMessage,
    int? unreadCustomer,
    int? unreadPro,
    bool? reviewed,
  }) {
    _bookings[b.id] = Booking(
      id: b.id,
      customerId: b.customerId,
      customerName: b.customerName,
      proId: b.proId,
      proName: b.proName,
      serviceId: b.serviceId,
      serviceName: b.serviceName,
      timeZone: b.timeZone,
      start: b.start,
      end: b.end,
      price: b.price,
      status: status ?? b.status,
      createdAt: b.createdAt,
      capturedAmount: captured ?? b.capturedAmount,
      refundNote: refundNote ?? b.refundNote,
      lastMessage: lastMessage ?? b.lastMessage,
      unreadCustomer: unreadCustomer ?? b.unreadCustomer,
      unreadPro: unreadPro ?? b.unreadPro,
      reviewed: reviewed ?? b.reviewed,
    );
    _changed();
  }

  ({Booking booking, Role role}) _mine(String bookingId) {
    final b = _bookings[bookingId];
    final me = _me;
    if (b == null || (b.customerId != me.id && b.proId != me.id)) throw const BackendException('Booking not found');
    return (booking: b, role: b.customerId == me.id ? Role.customer : Role.pro);
  }

  void _require(Booking b, BookingStatus to) {
    if (!canMove(b.status, to)) throw BackendException('This booking is ${b.status.name} and cannot become ${to.name}');
  }

  @override
  Future<void> respond(String bookingId, {required bool accept}) async {
    await _wait();
    final (:booking, :role) = _mine(bookingId);
    if (role != Role.pro) throw const BackendException('Only the pro can respond');
    final to = accept ? BookingStatus.accepted : BookingStatus.declined;
    _require(booking, to);
    _set(booking, status: to, refundNote: accept ? null : 'Declined by the pro. The card hold was released.');
  }

  @override
  Future<void> cancel(String bookingId) async {
    await _wait();
    final (:booking, :role) = _mine(bookingId);
    _require(booking, BookingStatus.cancelled);
    final quote = quoteCancellation(booking: booking, by: role, now: _now);
    _set(
      booking,
      status: BookingStatus.cancelled,
      captured: quote.fee,
      refundNote: quote.isFree
          ? (role == Role.pro
                ? 'Cancelled by the pro. The card hold was released.'
                : 'Cancelled. The card hold was released and nothing was charged.')
          : 'Cancelled less than 24 hours before the start. A late fee of ${quote.fee.format()} was charged; the rest of the hold was released.',
    );
  }

  @override
  Future<void> complete(String bookingId) async {
    await _wait();
    final (:booking, :role) = _mine(bookingId);
    if (role != Role.pro) throw const BackendException('Only the pro can complete a job');
    if (!canComplete(booking, _now)) throw const BackendException('The job has not started yet');
    _set(booking, status: BookingStatus.completed, captured: booking.price);
  }

  @override
  Future<void> review(String bookingId, {required int rating, required String text}) async {
    await _wait();
    final (:booking, :role) = _mine(bookingId);
    if (role != Role.customer) throw const BackendException('Only the customer can review');
    if (booking.status != BookingStatus.completed) throw const BackendException('Only completed jobs can be reviewed');
    if (booking.reviewed) throw const BackendException('You already reviewed this job');
    if (rating < 1 || rating > 5) throw const BackendException('Rating must be 1 to 5');
    final pro = _pros[booking.proId]!;
    _pros[pro.id] = pro.copyWith(ratingSum: pro.ratingSum + rating, ratingCount: pro.ratingCount + 1);
    (_reviews[pro.id] ??= []).add(
      Review(
        bookingId: bookingId,
        customerName: booking.customerName.split(' ').first,
        rating: rating,
        text: text.trim(),
        serviceName: booking.serviceName,
        createdAt: _now,
      ),
    );
    _set(booking, reviewed: true);
  }

  // ------------------------------------------------------------------ chat

  @override
  Stream<List<ChatMessage>> watchMessages(String bookingId) => _watch(() => [...?_messages[bookingId]]);

  @override
  Future<void> sendMessage(String bookingId, String text) async {
    final (:booking, :role) = _mine(bookingId);
    final trimmed = text.trim();
    if (trimmed.isEmpty || trimmed.length > 2000) throw const BackendException('Messages are 1 to 2,000 characters');
    if (!const {BookingStatus.requested, BookingStatus.accepted, BookingStatus.completed}.contains(booking.status)) {
      throw const BackendException('Chat opens once the booking is requested');
    }
    _post(booking, senderId: _me.id, text: trimmed, fromCustomer: role == Role.customer);

    if (autoReplies && role == Role.customer && booking.proId != DemoSeed.proId) {
      Timer(const Duration(seconds: 2), () {
        final current = _bookings[bookingId];
        if (current == null) return;
        _post(current, senderId: current.proId, text: 'Got it, thanks. See you then.', fromCustomer: false);
        _notices.add(Notice(title: current.proName, body: 'Got it, thanks. See you then.', bookingId: bookingId));
      });
    }
  }

  void _post(Booking b, {required String senderId, required String text, required bool fromCustomer}) {
    (_messages[b.id] ??= []).add(ChatMessage(id: 'm${++_ids}', senderId: senderId, text: text, sentAt: _now));
    _set(
      b,
      lastMessage: text,
      unreadPro: fromCustomer ? b.unreadPro + 1 : null,
      unreadCustomer: fromCustomer ? null : b.unreadCustomer + 1,
    );
  }

  @override
  Future<void> markRead(Booking booking, Role role) async {
    final b = _bookings[booking.id];
    if (b == null || b.unreadFor(role) == 0) return;
    _set(b, unreadCustomer: role == Role.customer ? 0 : null, unreadPro: role == Role.pro ? 0 : null);
  }

  // ------------------------------------------------------------------ payouts

  @override
  Future<Uri> onboardingLink() async {
    await _wait();
    return Uri.parse('https://docs.stripe.com/connect/express-accounts');
  }

  @override
  Stream<List<Payout>> watchPayouts(String proId) => _watch(() => proId == DemoSeed.proId ? _payouts : const <Payout>[]);

  @override
  Stream<Notice> get notices => _notices.stream;
}
