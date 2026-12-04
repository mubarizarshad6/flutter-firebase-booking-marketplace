import 'package:material_ui/material_ui.dart';

import '../../data/payments.dart';
import '../../domain/money.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';

/// Demo mode's stand-in for the Stripe PaymentSheet. It shows exactly what the
/// real flow does (a hold, not a charge) and then reports the authorisation the
/// way the Stripe webhook does in production. No card data is collected.
Future<PaymentOutcome> showDemoCardSheet(
  BuildContext context, {
  required Cents amount,
  required String proName,
  required Future<void> Function() onAuthorise,
}) async {
  final result = await showModalBottomSheet<PaymentOutcome>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: context.scheme.surface,
    builder: (context) => _DemoCardSheet(amount: amount, proName: proName, onAuthorise: onAuthorise),
  );
  return result ?? PaymentOutcome.cancelled;
}

class _DemoCardSheet extends StatefulWidget {
  const _DemoCardSheet({required this.amount, required this.proName, required this.onAuthorise});

  final Cents amount;
  final String proName;
  final Future<void> Function() onAuthorise;

  @override
  State<_DemoCardSheet> createState() => _DemoCardSheetState();
}

class _DemoCardSheetState extends State<_DemoCardSheet> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Hold ${widget.amount.format()}', style: context.text.headlineSmall),
          const SizedBox(height: 4),
          Text(
            'Paid to ${widget.proName} through Handy. Charged only when the job is done.',
            style: context.text.bodyMedium?.copyWith(color: context.colors.muted),
          ),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: context.colors.border),
            ),
            child: Row(
              children: [
                Icon(Icons.credit_card, color: context.scheme.primary),
                const SizedBox(width: 12),
                Expanded(child: Text('Visa ending 4242', style: context.text.titleSmall)),
                Text('Test card', style: context.text.bodySmall),
              ],
            ),
          ),
          const SizedBox(height: 12),
          const NoteBox(
            icon: Icons.science_outlined,
            title: 'Demo mode',
            body: 'No real payment is made. With a Stripe key configured, the Stripe PaymentSheet appears here instead, with cards, Apple Pay and Google Pay.',
          ),
          const SizedBox(height: 18),
          FilledButton(
            onPressed: _busy
                ? null
                : () async {
                    setState(() => _busy = true);
                    await widget.onAuthorise();
                    if (context.mounted) Navigator.of(context).pop(PaymentOutcome.authorised);
                  },
            child: _busy
                ? SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: context.scheme.onPrimary))
                : Text('Authorise ${widget.amount.format()}'),
          ),
        ],
      ),
    ),
  );
}
