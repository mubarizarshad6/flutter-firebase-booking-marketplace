import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/backend.dart';
import '../../data/demo/demo_backend.dart';
import '../../data/payments.dart';
import '../../domain/booking_rules.dart';
import '../../domain/models.dart';
import '../../domain/slot_engine.dart';
import '../../state/providers.dart';
import '../../ui/format.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import 'demo_card_sheet.dart';
import 'slot_board.dart';

String _newKey() {
  final r = Random.secure();
  return List.generate(24, (_) => r.nextInt(16).toRadixString(16)).join();
}

class BookScreen extends ConsumerStatefulWidget {
  const BookScreen({super.key, required this.proId, required this.serviceId});

  final String proId;
  final String serviceId;

  @override
  ConsumerState<BookScreen> createState() => _BookScreenState();
}

class _BookScreenState extends ConsumerState<BookScreen> {
  DateTime? _slot;
  bool _busy = false;

  /// One key per chosen time: a double tap or a retry reuses it, so the server
  /// returns the same booking instead of creating a second one.
  final _keys = <DateTime, String>{};

  Future<void> _submit(Pro pro, Service service) async {
    final slot = _slot;
    if (slot == null) return;
    setState(() => _busy = true);
    final backend = ref.read(backendProvider);
    try {
      final checkout = await backend.createBooking(
        proId: pro.id,
        serviceId: service.id,
        start: slot,
        idempotencyKey: _keys.putIfAbsent(slot, _newKey),
      );
      if (!mounted) return;
      final outcome = backend is DemoBackend
          ? await showDemoCardSheet(
              context,
              amount: service.price,
              proName: pro.name,
              onAuthorise: () => backend.confirmAuthorization(checkout.bookingId),
            )
          : await StripePaymentGateway().authorise(checkout: checkout, amount: service.price);
      if (!mounted) return;
      if (outcome == PaymentOutcome.authorised) {
        context.go('/bookings');
        unawaited(context.push('/booking/${checkout.bookingId}'));
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Request sent to ${pro.name.split(' ').first}. Your card is on hold, not charged.')));
      }
    } on BackendException catch (e) {
      if (!mounted) return;
      if (e.code == 'already-exists') {
        setState(() => _slot = null);
        ref.invalidate(busyProvider(pro.id));
      }
      showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pro = ref.watch(proProvider(widget.proId)).value;
    final busy = ref.watch(busyProvider(widget.proId));
    final service = pro?.service(widget.serviceId);
    if (pro == null || service == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));

    final now = ref.watch(clockProvider)();
    final slots = availableSlots(
      weeklyHours: pro.weeklyHours,
      timeZone: pro.timeZone,
      durationMinutes: service.durationMinutes,
      now: now,
      busy: [...?busy.value, ...pro.timeOff],
    );
    final lateFee = service.price.percent(lateCancellationFeePercent);
    final slot = _slot;

    return Scaffold(
      appBar: AppBar(title: Text(service.name)),
      body: Constrained(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 140),
          children: [
            Row(
              children: [
                ProAvatar(pro: pro, size: 44),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(pro.name, style: context.text.titleSmall),
                      Text('${duration(service.durationMinutes)}, ${service.price.format()}', style: context.text.bodySmall),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),
            SectionTitle(
              'Pick a time',
              trailing: Text('${pro.city.split(',').first} time (${zoneAbbreviation(now, pro.timeZone)})', style: context.text.bodySmall),
            ),
            if (busy.isLoading)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              )
            else
              SlotBoard(slots: slots, timeZone: pro.timeZone, selected: slot, onSelected: (t) => setState(() => _slot = t)),
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Summary', style: context.text.titleSmall),
                    const SizedBox(height: 8),
                    LineItem(service.name, service.price.format()),
                    LineItem(
                      'When',
                      slot == null ? 'Choose a time' : whenOf(slot, slot.add(Duration(minutes: service.durationMinutes)), pro.timeZone),
                      muted: slot == null,
                    ),
                    const Divider(height: 20),
                    LineItem('Held on your card today', service.price.format(), strong: true),
                    const LineItem('Charged', 'When the job is done', muted: true),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            NoteBox(
              icon: Icons.event_available_outlined,
              title: 'Free cancellation until 24 hours before',
              body: 'After that, cancelling costs ${lateFee.format()} (25%). If the pro cancels or declines, you pay nothing.',
            ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          decoration: BoxDecoration(
            color: context.scheme.surface,
            border: Border(top: BorderSide(color: context.colors.border)),
          ),
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
          child: Constrained(
            child: FilledButton(
              onPressed: slot == null || _busy ? null : () => _submit(pro, service),
              child: _busy
                  ? SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: context.scheme.onPrimary))
                  : Text(slot == null ? 'Choose a time' : 'Request booking and hold ${service.price.format()}'),
            ),
          ),
        ),
      ),
    );
  }
}
