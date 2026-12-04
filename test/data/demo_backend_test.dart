import 'package:flutter_test/flutter_test.dart';
import 'package:handy/src/data/backend.dart';
import 'package:handy/src/data/demo/demo_backend.dart';
import 'package:handy/src/data/demo/demo_seed.dart';
import 'package:handy/src/domain/models.dart';
import 'package:handy/src/domain/money.dart';
import 'package:handy/src/domain/slot_engine.dart';
import 'package:timezone/data/latest_10y.dart' as tzdata;

/// Friday 4 December 2026, 9:00 in Chicago.
final now = DateTime.utc(2026, 12, 4, 15);

void main() {
  setUpAll(tzdata.initializeTimeZones);

  late DateTime clock;
  late DemoBackend backend;

  setUp(() {
    clock = now;
    backend = DemoBackend(clock: () => clock, latency: Duration.zero, autoReplies: false);
  });

  Future<Pro> marcus() async => (await backend.watchPro('pro-marcus').first)!;

  Future<DateTime> firstSlot(Pro pro, String serviceId) async {
    final busy = await backend.busyTimes(pro.id);
    return availableSlots(
      weeklyHours: pro.weeklyHours,
      timeZone: pro.timeZone,
      durationMinutes: pro.service(serviceId)!.durationMinutes,
      now: clock,
      busy: busy,
    ).first;
  }

  Future<Booking> booking(String id) async => (await backend.watchBooking(id).first)!;

  test('the same idempotency key returns the same booking', () async {
    final pro = await marcus();
    final start = await firstSlot(pro, 'repair');
    final a = await backend.createBooking(proId: pro.id, serviceId: 'repair', start: start, idempotencyKey: 'key-1');
    final b = await backend.createBooking(proId: pro.id, serviceId: 'repair', start: start, idempotencyKey: 'key-1');
    expect(b.bookingId, a.bookingId);
  });

  test('an overlapping time is refused once taken, and the slot disappears', () async {
    final pro = await marcus();
    final start = await firstSlot(pro, 'assembly');
    await backend.createBooking(proId: pro.id, serviceId: 'assembly', start: start, idempotencyKey: 'a');

    await expectLater(
      backend.createBooking(proId: pro.id, serviceId: 'repair', start: start.add(const Duration(hours: 1)), idempotencyKey: 'b'),
      throwsA(isA<BackendException>().having((e) => e.code, 'code', 'already-exists')),
    );
    expect(await firstSlot(pro, 'assembly'), isNot(start));
  });

  test('a time off the schedule is refused even if the app offered it', () async {
    final pro = await marcus();
    await expectLater(
      backend.createBooking(proId: pro.id, serviceId: 'repair', start: DateTime.utc(2026, 12, 7, 3), idempotencyKey: 'x'),
      throwsA(isA<BackendException>()),
    );
  });

  test('authorisation moves a booking to requested; only its own pro can respond; cancelling before acceptance is free', () async {
    final pro = await marcus();
    final start = await firstSlot(pro, 'tv');
    final checkout = await backend.createBooking(proId: pro.id, serviceId: 'tv', start: start, idempotencyKey: 'tv');
    expect((await booking(checkout.bookingId)).status, BookingStatus.pendingPayment);

    await backend.confirmAuthorization(checkout.bookingId);
    expect((await booking(checkout.bookingId)).status, BookingStatus.requested);

    backend.switchRole(Role.pro);
    await expectLater(backend.respond(checkout.bookingId, accept: true), throwsA(isA<BackendException>()), reason: 'Rosa is not this pro');

    backend.switchRole(Role.customer);
    clock = start.subtract(const Duration(hours: 3));
    await backend.cancel(checkout.bookingId);
    final cancelled = await booking(checkout.bookingId);
    expect(cancelled.status, BookingStatus.cancelled);
    expect(cancelled.capturedAmount, Cents.zero, reason: 'not accepted yet, so free');
  });

  test('cancelling an accepted job inside 24 hours charges a 25% late fee', () async {
    final tv = await booking('bk-tv');
    clock = tv.start.subtract(const Duration(hours: 3));
    await backend.cancel(tv.id);
    final cancelled = await booking(tv.id);
    expect(cancelled.capturedAmount, const Cents(3500));
    expect(cancelled.refundNote, contains(r'$35.00'));
  });

  test('a pro completes a job only once it has started, then the customer reviews once', () async {
    backend.switchRole(Role.pro);
    final maya = await booking('bk-maya');
    await expectLater(backend.complete(maya.id), throwsA(isA<BackendException>()));

    clock = maya.start.add(const Duration(minutes: 5));
    await backend.complete(maya.id);
    expect((await booking(maya.id)).capturedAmount, maya.price);
  });

  test('reviews update the rating and cannot be repeated', () async {
    final before = (await backend.watchPro(DemoSeed.proId).first)!;
    await backend.review('bk-clean-past', rating: 4, text: 'Good job');
    final after = (await backend.watchPro(DemoSeed.proId).first)!;
    expect(after.ratingCount, before.ratingCount + 1);
    expect(after.ratingSum, before.ratingSum + 4);
    await expectLater(backend.review('bk-clean-past', rating: 5, text: ''), throwsA(isA<BackendException>()));
  });

  test('chat counts unread for the other side and clears on read', () async {
    await backend.sendMessage('bk-tv', 'Running 10 minutes late');
    var b = await booking('bk-tv');
    expect(b.unreadPro, 1);
    expect(b.lastMessage, 'Running 10 minutes late');

    await backend.markRead(b, Role.customer);
    b = await booking('bk-tv');
    expect(b.unreadCustomer, 0);
    await expectLater(backend.sendMessage('bk-tv', '   '), throwsA(isA<BackendException>()));
  });

  test('people outside a booking cannot see or act on it', () async {
    backend.switchRole(Role.pro);
    await expectLater(backend.cancel('bk-tv'), throwsA(isA<BackendException>()));
    await expectLater(backend.sendMessage('bk-tv', 'hi'), throwsA(isA<BackendException>()));
  });
}
