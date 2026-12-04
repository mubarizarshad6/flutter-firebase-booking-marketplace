import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../domain/models.dart';
import '../backend.dart';
import 'mappers.dart';

/// Production backend: Firestore for reads (guarded by security rules) and
/// callable Cloud Functions for every action that touches money or status.
class FirebaseBackend implements Backend {
  FirebaseBackend({FirebaseFirestore? firestore, FirebaseAuth? auth, FirebaseFunctions? functions})
    : _db = firestore ?? FirebaseFirestore.instance,
      _auth = auth ?? FirebaseAuth.instance,
      _fns = functions ?? FirebaseFunctions.instance;

  final FirebaseFirestore _db;
  final FirebaseAuth _auth;
  final FirebaseFunctions _fns;
  final _notices = StreamController<Notice>.broadcast();

  @override
  bool get isDemo => false;

  /// Foreground pushes are forwarded here by the push service.
  void showNotice(Notice notice) => _notices.add(notice);

  @override
  Stream<Notice> get notices => _notices.stream;

  Future<T> _call<T>(String name, Map<String, Object?> data) async {
    try {
      final result = await _fns.httpsCallable(name).call<Object?>(data);
      return result.data as T;
    } on FirebaseFunctionsException catch (e) {
      throw BackendException(e.message ?? 'Something went wrong', code: e.code);
    }
  }

  // ------------------------------------------------------------------ session

  @override
  Stream<AppUser?> watchUser() => _auth.userChanges().asyncExpand((user) {
    if (user == null) return Stream.value(null);
    return _db.doc('users/${user.uid}').snapshots().map((snap) {
      final d = snap.data();
      if (d == null) return null;
      return AppUser(
        id: user.uid,
        displayName: d['displayName'] as String,
        role: d['role'] == 'pro' ? Role.pro : Role.customer,
        email: user.email,
      );
    });
  });

  @override
  Future<void> signOut() => _auth.signOut();

  String get _uid {
    final uid = _auth.currentUser?.uid;
    if (uid == null) throw const BackendException('Sign in first');
    return uid;
  }

  // ------------------------------------------------------------------ pros

  @override
  Stream<List<Pro>> watchPros() => _db
      .collection('pros')
      .where('chargesEnabled', isEqualTo: true)
      .limit(50)
      .snapshots()
      .map((s) => [for (final d in s.docs) proFromDoc(d.id, d.data())]);

  @override
  Stream<Pro?> watchPro(String proId) => _db.doc('pros/$proId').snapshots().map((s) => s.exists ? proFromDoc(s.id, s.data()!) : null);

  @override
  Stream<List<Review>> watchReviews(String proId) => _db
      .collection('reviews')
      .where('proId', isEqualTo: proId)
      .orderBy('createdAt', descending: true)
      .limit(20)
      .snapshots()
      .map((s) => [for (final d in s.docs) reviewFromDoc(d.id, d.data())]);

  @override
  Future<List<Interval>> busyTimes(String proId) async {
    final data = await _call<Map<Object?, Object?>>('scheduleGet', {'proId': proId});
    return [
      for (final b in (data['busy']! as List)) Interval(DateTime.parse((b as Map)['start'] as String), DateTime.parse(b['end'] as String)),
    ];
  }

  // ------------------------------------------------------------------ bookings

  @override
  Stream<List<Booking>> watchMyBookings(AppUser user) => _db
      .collection('bookings')
      .where(user.role == Role.customer ? 'customerId' : 'proId', isEqualTo: user.id)
      .orderBy('start', descending: true)
      .limit(100)
      .snapshots()
      .map((s) => [for (final d in s.docs) bookingFromDoc(d.id, d.data())]..sort((a, b) => a.start.compareTo(b.start)));

  @override
  Stream<Booking?> watchBooking(String bookingId) =>
      _db.doc('bookings/$bookingId').snapshots().map((s) => s.exists ? bookingFromDoc(s.id, s.data()!) : null);

  @override
  Future<Checkout> createBooking({
    required String proId,
    required String serviceId,
    required DateTime start,
    required String idempotencyKey,
  }) async {
    final data = await _call<Map<Object?, Object?>>('bookingCreate', {
      'proId': proId,
      'serviceId': serviceId,
      'start': start.toUtc().toIso8601String(),
      'idempotencyKey': idempotencyKey,
    });
    return Checkout(bookingId: data['bookingId']! as String, clientSecret: data['clientSecret'] as String?);
  }

  @override
  Future<void> respond(String bookingId, {required bool accept}) =>
      _call<Object?>('bookingRespond', {'bookingId': bookingId, 'accept': accept});

  @override
  Future<void> cancel(String bookingId) => _call<Object?>('bookingCancel', {'bookingId': bookingId});

  @override
  Future<void> complete(String bookingId) => _call<Object?>('bookingComplete', {'bookingId': bookingId});

  @override
  Future<void> review(String bookingId, {required int rating, required String text}) =>
      _call<Object?>('reviewSubmit', {'bookingId': bookingId, 'rating': rating, 'text': text});

  // ------------------------------------------------------------------ chat

  @override
  Stream<List<ChatMessage>> watchMessages(String bookingId) => _db
      .collection('bookings/$bookingId/messages')
      .orderBy('sentAt')
      .limitToLast(200)
      .snapshots()
      .map((s) => [for (final d in s.docs) messageFromDoc(d.id, d.data())]);

  @override
  Future<void> sendMessage(String bookingId, String text) async {
    try {
      // Security rules check the sender, length and server time.
      await _db.collection('bookings/$bookingId/messages').add({
        'senderId': _uid,
        'text': text.trim(),
        'sentAt': FieldValue.serverTimestamp(),
      });
    } on FirebaseException catch (e) {
      throw BackendException(e.code == 'permission-denied' ? 'This chat is closed' : (e.message ?? 'Message not sent'));
    }
  }

  @override
  Future<void> markRead(Booking booking, Role role) async {
    if (booking.unreadFor(role) == 0) return;
    await _db.doc('bookings/${booking.id}').update({role == Role.customer ? 'unreadCustomer' : 'unreadPro': 0});
  }

  // ------------------------------------------------------------------ payouts

  @override
  Future<Uri> onboardingLink() async {
    final data = await _call<Map<Object?, Object?>>('connectOnboarding', const {});
    return Uri.parse(data['url']! as String);
  }

  @override
  Stream<List<Payout>> watchPayouts(String proId) => _db
      .collection('proPrivate/$proId/payouts')
      .orderBy('arrivalDate', descending: true)
      .limit(20)
      .snapshots()
      .map((s) => [for (final d in s.docs) payoutFromDoc(d.id, d.data())]);
}
