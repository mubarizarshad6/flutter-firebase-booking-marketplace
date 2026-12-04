import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/models.dart';
import '../../state/providers.dart';
import '../../ui/format.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';

class BookingsScreen extends ConsumerWidget {
  const BookingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(userProvider).value;
    final bookings = ref.watch(myBookingsProvider).value ?? const [];
    final now = ref.watch(clockProvider)().toUtc();
    if (user == null) return const SizedBox.shrink();

    final upcoming = bookings.where((b) => !b.status.isFinal && b.end.isAfter(now.subtract(const Duration(hours: 12)))).toList();
    final past = bookings.where((b) => !upcoming.contains(b)).toList().reversed.toList();

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text(user.role == Role.customer ? 'My bookings' : 'Schedule', style: context.text.headlineSmall),
          bottom: TabBar(
            tabs: [
              Tab(text: 'Upcoming (${upcoming.length})'),
              const Tab(text: 'Past'),
            ],
            labelStyle: context.text.labelLarge,
            indicatorSize: TabBarIndicatorSize.label,
          ),
        ),
        body: TabBarView(
          children: [
            _BookingList(
              bookings: upcoming,
              role: user.role,
              empty: user.role == Role.customer ? 'Book a pro and it shows up here.' : 'New requests and confirmed jobs show up here.',
            ),
            _BookingList(bookings: past, role: user.role, empty: 'Finished and cancelled bookings show up here.'),
          ],
        ),
      ),
    );
  }
}

class _BookingList extends StatelessWidget {
  const _BookingList({required this.bookings, required this.role, required this.empty});

  final List<Booking> bookings;
  final Role role;
  final String empty;

  @override
  Widget build(BuildContext context) {
    if (bookings.isEmpty) return EmptyState(icon: Icons.event_note_outlined, title: 'Nothing here yet', body: empty);
    return Constrained(
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        itemCount: bookings.length,
        separatorBuilder: (_, _) => const SizedBox(height: 12),
        itemBuilder: (_, i) => BookingCard(booking: bookings[i], role: role),
      ),
    );
  }
}

class BookingCard extends StatelessWidget {
  const BookingCard({super.key, required this.booking, required this.role});

  final Booking booking;
  final Role role;

  @override
  Widget build(BuildContext context) {
    final b = booking;
    final unread = b.unreadFor(role);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push('/booking/${b.id}'),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  InitialsAvatar(name: b.otherPartyName(role)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(b.otherPartyName(role), style: context.text.titleSmall),
                        Text(b.serviceName, style: context.text.bodySmall),
                      ],
                    ),
                  ),
                  StatusChip(status: b.status, role: role),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Icon(Icons.event_outlined, size: 17, color: context.colors.muted),
                  const SizedBox(width: 6),
                  Expanded(child: Text(whenOf(b.start, b.end, b.timeZone), style: context.text.labelMedium)),
                  Text(b.price.format(), style: context.text.labelMedium),
                ],
              ),
              if (b.lastMessage != null) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    Icon(Icons.chat_bubble_outline, size: 16, color: unread > 0 ? context.scheme.primary : context.colors.muted),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        b.lastMessage!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: unread > 0 ? context.text.labelMedium : context.text.bodySmall,
                      ),
                    ),
                    if (unread > 0)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(color: context.scheme.primary, borderRadius: BorderRadius.circular(99)),
                        child: Text('$unread new', style: context.text.labelSmall?.copyWith(color: context.scheme.onPrimary)),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
