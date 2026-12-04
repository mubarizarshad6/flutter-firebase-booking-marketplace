import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/models.dart';
import '../../domain/money.dart';
import '../../state/providers.dart';
import '../../ui/format.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import '../bookings/bookings_screen.dart';

class ProHomeScreen extends ConsumerWidget {
  const ProHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(userProvider).value;
    final pro = user == null ? null : ref.watch(proProvider(user.id)).value;
    final bookings = ref.watch(myBookingsProvider).value ?? const [];
    final now = ref.watch(clockProvider)().toUtc();
    if (user == null) return const SizedBox.shrink();

    final requests = bookings.where((b) => b.status == BookingStatus.requested).toList();
    final upcoming = bookings.where((b) => b.status == BookingStatus.accepted && b.end.isAfter(now)).take(3).toList();
    final weekAgo = now.subtract(const Duration(days: 7));
    final earned = bookings
        .where((b) => b.capturedAmount.value > 0 && b.start.isAfter(weekAgo))
        .fold(Cents.zero, (sum, b) => sum + proEarnings(b.capturedAmount));
    final booked = bookings.where((b) => b.status == BookingStatus.accepted).fold(Cents.zero, (sum, b) => sum + proEarnings(b.price));

    return Scaffold(
      body: SafeArea(
        child: Constrained(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
            children: [
              Text('Hi ${user.displayName.split(' ').first}', style: context.text.bodyLarge?.copyWith(color: context.colors.muted)),
              Semantics(container: true, header: true, child: Text('Your jobs', style: context.text.displaySmall)),
              const SizedBox(height: 16),
              if (pro != null && !pro.payoutsEnabled) ...[
                NoteBox(
                  icon: Icons.account_balance_outlined,
                  title: 'Finish payout setup',
                  body: 'Customers can book you once Stripe has verified your details. Open Account to continue.',
                  tone: NoteTone.warning,
                ),
                const SizedBox(height: 16),
              ],
              Row(
                children: [
                  Expanded(
                    child: _Stat(label: 'Earned, last 7 days', value: earned.format(showCents: false)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _Stat(label: 'Booked, after fees', value: booked.format(showCents: false)),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              SectionTitle(
                requests.isEmpty ? 'No new requests' : (requests.length == 1 ? '1 new request' : '${requests.length} new requests'),
              ),
              if (requests.isEmpty)
                Text(
                  'When a customer books you, the request appears here. Their card is already on hold.',
                  style: context.text.bodyMedium?.copyWith(color: context.colors.muted),
                )
              else
                for (final b in requests)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: BookingCard(booking: b, role: Role.pro),
                  ),
              const SizedBox(height: 16),
              SectionTitle(
                'Next up',
                trailing: TextButton(onPressed: () => context.go('/bookings'), child: const Text('Full schedule')),
              ),
              if (upcoming.isEmpty)
                Text('No confirmed jobs yet.', style: context.text.bodyMedium?.copyWith(color: context.colors.muted))
              else
                for (final b in upcoming)
                  Card(
                    margin: const EdgeInsets.only(bottom: 10),
                    child: ListTile(
                      onTap: () => context.push('/booking/${b.id}'),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                      leading: _DayBadge(utc: b.start, timeZone: b.timeZone),
                      title: Text(b.customerName, style: context.text.titleSmall),
                      subtitle: Text('${timeOf(b.start, b.timeZone)}, ${b.serviceName}', style: context.text.bodySmall),
                      trailing: b.unreadPro > 0
                          ? Badge(label: Text('${b.unreadPro}'), child: const Icon(Icons.chat_bubble_outline))
                          : const Icon(Icons.chevron_right),
                    ),
                  ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(value, style: context.text.headlineSmall),
          const SizedBox(height: 2),
          Text(label, style: context.text.bodySmall),
        ],
      ),
    ),
  );
}

class _DayBadge extends StatelessWidget {
  const _DayBadge({required this.utc, required this.timeZone});

  final DateTime utc;
  final String timeZone;

  @override
  Widget build(BuildContext context) {
    final l = local(utc, timeZone);
    return Container(
      width: 48,
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(color: context.colors.primarySoft, borderRadius: BorderRadius.circular(12)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(dayOf(utc, timeZone).split(',').first, style: context.text.labelSmall?.copyWith(color: context.scheme.primary)),
          Text('${l.day}', style: context.text.titleMedium?.copyWith(color: context.scheme.primary, height: 1.1)),
        ],
      ),
    );
  }
}
