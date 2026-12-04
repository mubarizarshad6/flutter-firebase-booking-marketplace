import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'data/backend.dart';
import 'domain/models.dart';
import 'features/account/account_screen.dart';
import 'features/account/sign_in_screen.dart';
import 'features/bookings/booking_screen.dart';
import 'features/bookings/bookings_screen.dart';
import 'features/bookings/chat_screen.dart';
import 'features/customer/book_screen.dart';
import 'features/customer/discover_screen.dart';
import 'features/customer/pro_profile_screen.dart';
import 'features/pro/pro_home_screen.dart';
import 'state/providers.dart';
import 'ui/theme.dart';

final _rootKey = GlobalKey<NavigatorState>();

final routerProvider = Provider<GoRouter>((ref) {
  final refresh = ValueNotifier(0);
  ref.listen(userProvider, (_, _) => refresh.value++);
  ref.onDispose(refresh.dispose);

  return GoRouter(
    navigatorKey: _rootKey,
    initialLocation: '/home',
    refreshListenable: refresh,
    redirect: (context, state) {
      final user = ref.read(userProvider);
      if (user.isLoading) return null;
      final signedIn = user.value != null;
      final atSignIn = state.matchedLocation == '/sign-in';
      if (!signedIn) return atSignIn ? null : '/sign-in';
      return atSignIn ? '/home' : null;
    },
    routes: [
      GoRoute(path: '/sign-in', builder: (_, _) => const SignInScreen()),
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => _Shell(shell: shell),
        branches: [
          StatefulShellBranch(
            routes: [GoRoute(path: '/home', builder: (_, _) => const _Home())],
          ),
          StatefulShellBranch(
            routes: [GoRoute(path: '/bookings', builder: (_, _) => const BookingsScreen())],
          ),
          StatefulShellBranch(
            routes: [GoRoute(path: '/account', builder: (_, _) => const AccountScreen())],
          ),
        ],
      ),
      GoRoute(
        parentNavigatorKey: _rootKey,
        path: '/pro/:id',
        builder: (_, s) => ProProfileScreen(proId: s.pathParameters['id']!),
      ),
      GoRoute(
        parentNavigatorKey: _rootKey,
        path: '/pro/:id/book/:service',
        builder: (_, s) => BookScreen(proId: s.pathParameters['id']!, serviceId: s.pathParameters['service']!),
      ),
      GoRoute(
        parentNavigatorKey: _rootKey,
        path: '/booking/:id',
        builder: (_, s) => BookingScreen(bookingId: s.pathParameters['id']!),
      ),
      GoRoute(
        parentNavigatorKey: _rootKey,
        path: '/booking/:id/chat',
        builder: (_, s) => ChatScreen(bookingId: s.pathParameters['id']!),
      ),
    ],
  );
});

class HandyApp extends ConsumerWidget {
  const HandyApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => MaterialApp.router(
    title: 'Handy',
    debugShowCheckedModeBanner: false,
    theme: buildTheme(Brightness.light),
    darkTheme: buildTheme(Brightness.dark),
    routerConfig: ref.watch(routerProvider),
  );
}

/// Customers discover pros; pros see their jobs.
class _Home extends ConsumerWidget {
  const _Home();

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ref.watch(userProvider).value?.role == Role.pro ? const ProHomeScreen() : const DiscoverScreen();
}

class _Shell extends ConsumerStatefulWidget {
  const _Shell({required this.shell});

  final StatefulNavigationShell shell;

  @override
  ConsumerState<_Shell> createState() => _ShellState();
}

class _ShellState extends ConsumerState<_Shell> {
  StreamSubscription<Notice>? _notices;

  void _openFromPush() {
    final id = openedBooking.value;
    if (id == null || !mounted) return;
    openedBooking.value = null;
    context.push('/booking/$id');
  }

  @override
  void initState() {
    super.initState();
    openedBooking.addListener(_openFromPush);
    WidgetsBinding.instance.addPostFrameCallback((_) => _openFromPush());
    // Foreground notifications (FCM in production, simulated in the demo) as banners.
    _notices = ref.read(backendProvider).notices.listen((n) {
      if (!mounted) return;
      // The open chat already shows its new messages; a banner on top would repeat them.
      // .last is the top of the stack, including pushed routes (.uri stays on the base route).
      final path = ref.read(routerProvider).routerDelegate.currentConfiguration.last.matchedLocation;
      if (n.bookingId != null && path == '/booking/${n.bookingId}/chat') return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(n.title, style: const TextStyle(fontWeight: FontWeight.w600)),
              if (n.body.isNotEmpty) Text(n.body),
            ],
          ),
          action: n.bookingId == null ? null : SnackBarAction(label: 'Open', onPressed: () => context.push('/booking/${n.bookingId}')),
          // An action makes a SnackBar stay until tapped; notices should pass on their own.
          persist: false,
          duration: const Duration(seconds: 5),
        ),
      );
    });
  }

  @override
  void dispose() {
    openedBooking.removeListener(_openFromPush);
    _notices?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final role = ref.watch(userProvider).value?.role ?? Role.customer;
    final bookings = ref.watch(myBookingsProvider).value ?? const [];
    final unread =
        bookings.fold<int>(0, (n, b) => n + b.unreadFor(role)) +
        (role == Role.pro ? bookings.where((b) => b.status == BookingStatus.requested).length : 0);

    return Scaffold(
      body: widget.shell,
      bottomNavigationBar: NavigationBar(
        selectedIndex: widget.shell.currentIndex,
        onDestinationSelected: (i) => widget.shell.goBranch(i, initialLocation: i == widget.shell.currentIndex),
        destinations: [
          NavigationDestination(
            icon: Icon(role == Role.pro ? Icons.inbox_outlined : Icons.search),
            selectedIcon: Icon(role == Role.pro ? Icons.inbox : Icons.search),
            label: role == Role.pro ? 'Jobs' : 'Discover',
          ),
          NavigationDestination(
            icon: Badge(isLabelVisible: unread > 0, label: Text('$unread'), child: const Icon(Icons.event_note_outlined)),
            selectedIcon: Badge(isLabelVisible: unread > 0, label: Text('$unread'), child: const Icon(Icons.event_note)),
            label: role == Role.pro ? 'Schedule' : 'Bookings',
          ),
          const NavigationDestination(icon: Icon(Icons.person_outline), selectedIcon: Icon(Icons.person), label: 'Account'),
        ],
      ),
    );
  }
}
