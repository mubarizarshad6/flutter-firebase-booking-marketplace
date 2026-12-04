import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:handy/src/app.dart';
import 'package:handy/src/data/demo/demo_backend.dart';
import 'package:handy/src/domain/models.dart';
import 'package:handy/src/features/customer/book_screen.dart';
import 'package:handy/src/features/customer/pro_profile_screen.dart';
import 'package:handy/src/state/providers.dart';
import 'package:handy/src/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/data/latest_10y.dart' as tzdata;

/// Friday 4 December 2026, 9:00 in Chicago.
final now = DateTime.utc(2026, 12, 4, 15);

Future<DemoBackend> pumpApp(WidgetTester tester, {bool autoReplies = false}) async {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final backend = DemoBackend(clock: () => now, latency: Duration.zero, autoReplies: autoReplies);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [backendProvider.overrideWithValue(backend), clockProvider.overrideWithValue(() => now)],
      child: const HandyApp(),
    ),
  );
  await tester.pumpAndSettle();
  return backend;
}

void main() {
  setUpAll(tzdata.initializeTimeZones);

  testWidgets('a customer books a pro: service, time, hold, then waits for confirmation', (tester) async {
    await pumpApp(tester);
    expect(find.text('Book a local pro'), findsOneWidget);

    await tester.tap(find.text('Handyman'));
    await tester.pumpAndSettle();
    expect(find.text('Rosa Delgado'), findsNothing, reason: 'filtered out');
    await tester.tap(find.text('Marcus Bell'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Small repair'),
      200,
      scrollable: find.descendant(of: find.byType(ProProfileScreen), matching: find.byType(Scrollable)),
    );
    await tester.tap(find.text('Small repair'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose a time for small repair'));
    await tester.pumpAndSettle();

    // Friday's first slot after the 2-hour notice is 11:00 AM Chicago time.
    await tester.tap(find.text('11:00 AM').first);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Free cancellation until 24 hours before'),
      200,
      scrollable: find.descendant(of: find.byType(BookScreen), matching: find.byType(Scrollable)).first,
    );
    expect(find.textContaining('Fri, Dec 4, 11:00 AM'), findsOneWidget);

    await tester.tap(find.text(r'Request booking and hold $85.00'));
    // The button keeps a spinner while the payment sheet is open, so pump
    // for the sheet's animation instead of waiting for the screen to settle.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text(r'Hold $85.00'), findsOneWidget);
    await tester.tap(find.text(r'Authorise $85.00'));
    await tester.pumpAndSettle();

    expect(find.text('Waiting for Marcus to confirm'), findsOneWidget);
    expect(find.text('Held on your card'), findsOneWidget);
  });

  testWidgets('the pro sees the request with earnings after the fee and accepts it', (tester) async {
    final backend = await pumpApp(tester);
    backend.switchRole(Role.pro);
    await tester.pumpAndSettle();

    expect(find.text('Your jobs'), findsOneWidget);
    expect(find.text('1 new request'), findsOneWidget);
    await tester.tap(find.text('Leo Park'));
    await tester.pumpAndSettle();

    expect(find.text('Handy fee (10%)'), findsOneWidget);
    expect(find.text(r'$216.00'), findsOneWidget); // $240 deep clean minus 10%
    await tester.tap(find.text('Accept booking'));
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byType(StatusChip), matching: find.text('Confirmed')), findsOneWidget);
  });

  testWidgets('cancelling warns about the late fee before anything happens', (tester) async {
    final backend = await pumpApp(tester);
    await tester.tap(find.text('Bookings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Marcus Bell').first);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Cancel booking'));
    await tester.pumpAndSettle();
    expect(find.textContaining('You will not be charged'), findsOneWidget, reason: 'more than 24 hours ahead');
    await tester.tap(find.text('Keep booking'));
    await tester.pumpAndSettle();
    expect((await backend.watchBooking('bk-tv').first)!.status, BookingStatus.accepted);
  });

  testWidgets('chat shows the thread, clears unread and sends', (tester) async {
    final backend = await pumpApp(tester);
    await tester.tap(find.text('Bookings'));
    await tester.pumpAndSettle();
    expect(find.text('1 new'), findsOneWidget);

    await tester.tap(find.text('Marcus Bell').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Message Marcus'));
    await tester.pumpAndSettle();
    expect(find.text('No problem at all. Do you want the cables hidden in the wall or in a raceway?'), findsOneWidget);
    expect((await backend.watchBooking('bk-tv').first)!.unreadCustomer, 0);

    await tester.enterText(find.byType(TextField), 'See you Sunday!');
    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle();
    expect(find.text('See you Sunday!'), findsOneWidget);
  });

  testWidgets('a reply arriving in the open chat shows there, not as a banner', (tester) async {
    await pumpApp(tester, autoReplies: true);
    await tester.tap(find.text('Bookings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Marcus Bell').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Message Marcus'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'Thanks!');
    await tester.tap(find.byTooltip('Send'));
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('Got it, thanks. See you then.'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('a reply that arrives elsewhere shows a banner that goes away on its own', (tester) async {
    await pumpApp(tester, autoReplies: true);
    await tester.tap(find.text('Bookings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Marcus Bell').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Message Marcus'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Thanks!');
    await tester.tap(find.byTooltip('Send'));
    await tester.pump();
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();

    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.widgetWithText(SnackBar, 'Got it, thanks. See you then.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('a finished job asks for a review once', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('Bookings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Past'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rosa Delgado').first);
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('5 stars'));
    await tester.enterText(find.byType(TextField), 'Spotless, thank you.');
    await tester.tap(find.text('Post review'));
    await tester.pumpAndSettle();
    expect(find.text('Thanks for your review'), findsOneWidget);
  });
}
