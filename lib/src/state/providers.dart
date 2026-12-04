import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/backend.dart';
import '../domain/models.dart';

/// Set in main(): FirebaseBackend in production, DemoBackend otherwise.
final backendProvider = Provider<Backend>((ref) => throw UnimplementedError('Override backendProvider in main()'));

/// The clock, overridable in tests.
final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

final userProvider = StreamProvider<AppUser?>((ref) => ref.watch(backendProvider).watchUser());

final prosProvider = StreamProvider<List<Pro>>((ref) => ref.watch(backendProvider).watchPros());

final proProvider = StreamProvider.family<Pro?, String>((ref, id) => ref.watch(backendProvider).watchPro(id));

final reviewsProvider = StreamProvider.family<List<Review>, String>((ref, proId) => ref.watch(backendProvider).watchReviews(proId));

final busyProvider = FutureProvider.family<List<Interval>, String>((ref, proId) => ref.watch(backendProvider).busyTimes(proId));

final myBookingsProvider = StreamProvider<List<Booking>>((ref) {
  final user = ref.watch(userProvider).value;
  if (user == null) return Stream.value(const []);
  return ref.watch(backendProvider).watchMyBookings(user);
});

final bookingProvider = StreamProvider.family<Booking?, String>((ref, id) => ref.watch(backendProvider).watchBooking(id));

final messagesProvider = StreamProvider.family<List<ChatMessage>, String>((ref, id) => ref.watch(backendProvider).watchMessages(id));

final payoutsProvider = StreamProvider.family<List<Payout>, String>((ref, proId) => ref.watch(backendProvider).watchPayouts(proId));
