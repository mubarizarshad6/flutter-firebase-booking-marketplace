import 'package:flutter/foundation.dart';

import '../domain/models.dart';

/// Booking opened from a tapped push notification; the app shell navigates to it.
final openedBooking = ValueNotifier<String?>(null);

class AppUser {
  const AppUser({required this.id, required this.displayName, required this.role, this.email});

  final String id;
  final String displayName;
  final Role role;
  final String? email;
}

class Review {
  const Review({
    required this.bookingId,
    required this.customerName,
    required this.rating,
    required this.text,
    required this.serviceName,
    required this.createdAt,
  });

  final String bookingId;
  final String customerName;
  final int rating;
  final String text;
  final String serviceName;
  final DateTime createdAt;
}

/// What the server returns when a booking is created: the card still has to be authorised.
class Checkout {
  const Checkout({required this.bookingId, required this.clientSecret});

  final String bookingId;

  /// Stripe PaymentIntent client secret, or null when nothing is left to pay.
  final String? clientSecret;
}

/// A notification shown inside the app (foreground push, or a demo event).
class Notice {
  const Notice({required this.title, required this.body, this.bookingId});

  final String title;
  final String body;
  final String? bookingId;
}

/// A server-side refusal the user should read, e.g. "Someone just booked that time".
class BackendException implements Exception {
  const BackendException(this.message, {this.code});

  final String message;
  final String? code;

  @override
  String toString() => message;
}

/// Everything the screens can ask of the backend. Firebase in production;
/// an in-memory implementation with the same rules powers demo mode and tests.
abstract interface class Backend {
  bool get isDemo;

  Stream<AppUser?> watchUser();
  Future<void> signOut();

  Stream<List<Pro>> watchPros();
  Stream<Pro?> watchPro(String proId);
  Stream<List<Review>> watchReviews(String proId);

  /// Busy time ranges for a pro (no customer details), for the slot picker.
  Future<List<Interval>> busyTimes(String proId);

  Stream<List<Booking>> watchMyBookings(AppUser user);
  Stream<Booking?> watchBooking(String bookingId);

  /// Creates the booking and returns what is needed to authorise the card.
  /// Repeating a call with the same [idempotencyKey] returns the same booking.
  Future<Checkout> createBooking({
    required String proId,
    required String serviceId,
    required DateTime start,
    required String idempotencyKey,
  });

  Future<void> respond(String bookingId, {required bool accept});
  Future<void> cancel(String bookingId);
  Future<void> complete(String bookingId);
  Future<void> review(String bookingId, {required int rating, required String text});

  Stream<List<ChatMessage>> watchMessages(String bookingId);
  Future<void> sendMessage(String bookingId, String text);
  Future<void> markRead(Booking booking, Role role);

  /// Stripe Connect Express onboarding link for the signed-in pro.
  Future<Uri> onboardingLink();
  Stream<List<Payout>> watchPayouts(String proId);

  /// Foreground notifications to show as in-app banners.
  Stream<Notice> get notices;
}
