import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/backend.dart';
import '../../domain/booking_rules.dart';
import '../../domain/models.dart';
import '../../domain/money.dart';
import '../../state/providers.dart';
import '../../ui/format.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';

class BookingScreen extends ConsumerStatefulWidget {
  const BookingScreen({super.key, required this.bookingId});

  final String bookingId;

  @override
  ConsumerState<BookingScreen> createState() => _BookingScreenState();
}

class _BookingScreenState extends ConsumerState<BookingScreen> {
  String? _busy;

  Future<void> _run(String action, Future<void> Function(Backend) task, {String? done}) async {
    setState(() => _busy = action);
    try {
      await task(ref.read(backendProvider));
      if (mounted && done != null) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(done)));
    } on BackendException catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _confirmCancel(Booking b, Role role, DateTime now) async {
    final quote = quoteCancellation(booking: b, by: role, now: now);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Cancel this booking?'),
        content: Text(
          quote.isFree
              ? (role == Role.pro
                    ? '${b.customerName} is not charged, and the time opens up for other customers.'
                    : 'You will not be charged. The hold on your card is released.')
              : 'It starts in less than 24 hours, so a late fee of ${quote.fee.format()} is charged. The rest of the hold is released.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep booking')),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: context.colors.danger),
            child: Text(quote.isFree ? 'Cancel booking' : 'Cancel and pay ${quote.fee.format()}'),
          ),
        ],
      ),
    );
    if (ok == true) await _run('cancel', (be) => be.cancel(b.id), done: 'Booking cancelled');
  }

  @override
  Widget build(BuildContext context) {
    final booking = ref.watch(bookingProvider(widget.bookingId)).value;
    final user = ref.watch(userProvider).value;
    final now = ref.watch(clockProvider)().toUtc();
    if (booking == null || user == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final b = booking;
    final role = b.customerId == user.id ? Role.customer : Role.pro;
    final unread = b.unreadFor(role);

    return Scaffold(
      appBar: AppBar(title: Text(b.serviceName)),
      body: Constrained(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
          children: [
            Row(
              children: [
                InitialsAvatar(name: b.otherPartyName(role), size: 48),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(b.otherPartyName(role), style: context.text.titleMedium),
                      Text(role == Role.customer ? 'Your pro' : 'Customer', style: context.text.bodySmall),
                    ],
                  ),
                ),
                StatusChip(status: b.status, role: role),
              ],
            ),
            const SizedBox(height: 18),
            _Progress(status: b.status),
            const SizedBox(height: 18),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(longDayOf(b.start, b.timeZone), style: context.text.titleMedium),
                    const SizedBox(height: 2),
                    Text(
                      '${timeOf(b.start, b.timeZone)} – ${timeOf(b.end, b.timeZone)} ${zoneAbbreviation(b.start, b.timeZone)}',
                      style: context.text.bodyLarge,
                    ),
                    const Divider(height: 24),
                    ..._money(context, b, role),
                  ],
                ),
              ),
            ),
            if (b.refundNote != null) ...[
              const SizedBox(height: 12),
              NoteBox(
                icon: Icons.receipt_long_outlined,
                title: 'Payment update',
                body: b.refundNote,
                tone: b.capturedAmount.value > 0 ? NoteTone.warning : NoteTone.success,
              ),
            ],
            const SizedBox(height: 16),
            if (b.status != BookingStatus.pendingPayment && b.status != BookingStatus.paymentFailed)
              OutlinedButton.icon(
                onPressed: () => context.push('/booking/${b.id}/chat'),
                icon: Badge(isLabelVisible: unread > 0, label: Text('$unread'), child: const Icon(Icons.chat_bubble_outline)),
                label: Text('Message ${b.otherPartyName(role).split(' ').first}'),
              ),
            const SizedBox(height: 12),
            ..._actions(context, b, role, now),
            if (role == Role.customer && b.status == BookingStatus.completed) ...[
              const SizedBox(height: 20),
              b.reviewed
                  ? const NoteBox(icon: Icons.favorite_border, title: 'Thanks for your review', tone: NoteTone.success)
                  : _ReviewForm(
                      proName: b.proName,
                      busy: _busy == 'review',
                      onSubmit: (rating, text) => _run(
                        'review',
                        (be) => be.review(b.id, rating: rating, text: text),
                        done: 'Review posted',
                      ),
                    ),
            ],
          ],
        ),
      ),
    );
  }

  List<Widget> _money(BuildContext context, Booking b, Role role) {
    if (role == Role.pro) {
      final base = b.status == BookingStatus.completed || b.capturedAmount.value > 0 ? b.capturedAmount : b.price;
      return [
        LineItem('Price', b.price.format()),
        LineItem('Handy fee ($platformFeePercent%)', '-${platformFee(base).format()}', muted: true),
        LineItem(b.status == BookingStatus.completed ? 'Paid to you' : 'You will receive', proEarnings(base).format(), strong: true),
      ];
    }
    final charged = b.capturedAmount.value > 0;
    return [
      LineItem(b.serviceName, b.price.format()),
      if (charged)
        LineItem('Charged', b.capturedAmount.format(), strong: true)
      else if (b.status.isOpen || b.status == BookingStatus.pendingPayment)
        LineItem('Held on your card', b.price.format(), strong: true)
      else
        const LineItem('Charged', r'$0.00', strong: true),
      if (b.status.isOpen) const LineItem('Charged', 'When the job is done', muted: true),
    ];
  }

  List<Widget> _actions(BuildContext context, Booking b, Role role, DateTime now) {
    final busy = _busy != null;
    final spinner = SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: context.scheme.onPrimary));
    final widgets = <Widget>[];

    if (role == Role.pro && b.status == BookingStatus.requested) {
      widgets.addAll([
        FilledButton(
          onPressed: busy
              ? null
              : () => _run(
                  'accept',
                  (be) => be.respond(b.id, accept: true),
                  done: 'Booking accepted. ${b.customerName.split(' ').first} has been notified.',
                ),
          child: _busy == 'accept' ? spinner : const Text('Accept booking'),
        ),
        const SizedBox(height: 10),
        OutlinedButton(
          onPressed: busy
              ? null
              : () => _run('decline', (be) => be.respond(b.id, accept: false), done: 'Declined. The customer was not charged.'),
          child: const Text('Decline'),
        ),
      ]);
    }
    if (role == Role.pro && b.status == BookingStatus.accepted) {
      final ready = canComplete(b, now);
      widgets.addAll([
        FilledButton(
          onPressed: busy || !ready
              ? null
              : () => _run(
                  'complete',
                  (be) => be.complete(b.id),
                  done: 'Job complete. ${proEarnings(b.price).format()} is on its way to you.',
                ),
          child: _busy == 'complete'
              ? spinner
              : Text(ready ? 'Mark job complete' : 'Complete from ${timeOf(b.start, b.timeZone)} on the day'),
        ),
        const SizedBox(height: 10),
      ]);
    }
    // A pro looking at a request already has Decline.
    final canCancel = b.status.isOpen && !(role == Role.pro && b.status == BookingStatus.requested);
    if (canCancel) {
      widgets.add(
        TextButton(
          onPressed: busy ? null : () => _confirmCancel(b, role, now),
          style: TextButton.styleFrom(foregroundColor: context.colors.danger, minimumSize: const Size.fromHeight(48)),
          child: const Text('Cancel booking'),
        ),
      );
    }
    if (role == Role.customer && b.status == BookingStatus.requested) {
      widgets.insert(
        0,
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: NoteBox(
            icon: Icons.hourglass_top_rounded,
            title: 'Waiting for ${b.proName.split(' ').first} to confirm',
            body: 'You will get a notification. If they decline, the hold on your card is released.',
            tone: NoteTone.warning,
          ),
        ),
      );
    }
    return widgets;
  }
}

/// Requested, confirmed, done. Ends red if the booking stopped early.
class _Progress extends StatelessWidget {
  const _Progress({required this.status});

  final BookingStatus status;

  @override
  Widget build(BuildContext context) {
    final steps = ['Requested', 'Confirmed', 'Done'];
    final reached = switch (status) {
      BookingStatus.pendingPayment => -1,
      BookingStatus.requested => 0,
      BookingStatus.accepted => 1,
      BookingStatus.completed => 2,
      _ => -2,
    };
    if (reached == -2) return const SizedBox.shrink();
    return Semantics(
      container: true,
      label: 'Progress: ${reached < 0 ? 'authorising card' : steps[reached]}',
      excludeSemantics: true,
      child: Row(
        children: [
          for (var i = 0; i < steps.length; i++) ...[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    height: 6,
                    decoration: BoxDecoration(
                      color: i <= reached ? context.scheme.primary : context.colors.border,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    steps[i],
                    style: context.text.labelSmall?.copyWith(color: i <= reached ? context.scheme.onSurface : context.colors.muted),
                  ),
                ],
              ),
            ),
            if (i < steps.length - 1) const SizedBox(width: 6),
          ],
        ],
      ),
    );
  }
}

class _ReviewForm extends StatefulWidget {
  const _ReviewForm({required this.proName, required this.busy, required this.onSubmit});

  final String proName;
  final bool busy;
  final Future<void> Function(int rating, String text) onSubmit;

  @override
  State<_ReviewForm> createState() => _ReviewFormState();
}

class _ReviewFormState extends State<_ReviewForm> {
  int _rating = 0;
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('How did ${widget.proName.split(' ').first} do?', style: context.text.titleMedium),
          const SizedBox(height: 8),
          Row(
            children: [
              for (var i = 1; i <= 5; i++)
                IconButton(
                  tooltip: '$i star${i == 1 ? '' : 's'}',
                  onPressed: () => setState(() => _rating = i),
                  icon: Icon(i <= _rating ? Icons.star_rounded : Icons.star_outline_rounded, size: 34, color: context.colors.warning),
                ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _text,
            maxLines: 3,
            maxLength: 1000,
            decoration: const InputDecoration(hintText: 'What went well? Anything to improve?'),
          ),
          const SizedBox(height: 8),
          FilledButton(
            onPressed: _rating == 0 || widget.busy ? null : () => widget.onSubmit(_rating, _text.text),
            child: const Text('Post review'),
          ),
        ],
      ),
    ),
  );
}
