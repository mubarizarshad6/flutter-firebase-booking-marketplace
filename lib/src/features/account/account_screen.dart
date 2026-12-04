import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/backend.dart';
import '../../data/demo/demo_backend.dart';
import '../../domain/models.dart';
import '../../state/providers.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';

class AccountScreen extends ConsumerWidget {
  const AccountScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(userProvider).value;
    final backend = ref.watch(backendProvider);
    if (user == null) return const SizedBox.shrink();

    return Scaffold(
      appBar: AppBar(title: Text('Account', style: context.text.headlineSmall)),
      body: Constrained(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            Card(
              child: ListTile(
                contentPadding: const EdgeInsets.all(14),
                leading: InitialsAvatar(name: user.displayName, size: 48),
                title: Text(user.displayName, style: context.text.titleMedium),
                subtitle: Text(
                  '${user.role == Role.pro ? 'Pro' : 'Customer'}${user.email == null ? '' : ', ${user.email}'}',
                  style: context.text.bodySmall,
                ),
              ),
            ),
            if (backend is DemoBackend) ...[
              const SizedBox(height: 24),
              const SectionTitle('Demo: see both sides'),
              Text(
                'Switch between Dana, a customer, and Rosa, a cleaner, to follow a booking from request to payout.',
                style: context.text.bodyMedium?.copyWith(color: context.colors.muted),
              ),
              const SizedBox(height: 12),
              SegmentedButton<Role>(
                segments: const [
                  ButtonSegment(value: Role.customer, label: Text('Customer'), icon: Icon(Icons.person_outline)),
                  ButtonSegment(value: Role.pro, label: Text('Pro'), icon: Icon(Icons.cleaning_services_outlined)),
                ],
                selected: {user.role},
                onSelectionChanged: (s) {
                  backend.switchRole(s.first);
                  context.go('/home');
                },
              ),
            ],
            if (user.role == Role.pro) ...[const SizedBox(height: 24), _Payouts(proId: user.id)],
            const SizedBox(height: 24),
            const SectionTitle('About'),
            Card(
              child: Column(
                children: [
                  ListTile(
                    title: const Text('Backend'),
                    trailing: Text(backend.isDemo ? 'Demo, on this device' : 'Firebase', style: context.text.bodySmall),
                  ),
                  const Divider(),
                  ListTile(
                    title: const Text('Payments'),
                    trailing: Text(backend.isDemo ? 'Simulated' : 'Stripe', style: context.text.bodySmall),
                  ),
                ],
              ),
            ),
            if (!backend.isDemo) ...[
              const SizedBox(height: 24),
              OutlinedButton(onPressed: () => backend.signOut(), child: const Text('Sign out')),
            ],
          ],
        ),
      ),
    );
  }
}

class _Payouts extends ConsumerStatefulWidget {
  const _Payouts({required this.proId});

  final String proId;

  @override
  ConsumerState<_Payouts> createState() => _PayoutsState();
}

class _PayoutsState extends ConsumerState<_Payouts> {
  bool _busy = false;

  Future<void> _openStripe() async {
    setState(() => _busy = true);
    try {
      final backend = ref.read(backendProvider);
      final link = await backend.onboardingLink();
      if (!mounted) return;
      if (backend.isDemo) {
        await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Stripe Connect onboarding'),
            content: const Text(
              'With a Stripe key configured, this opens Stripe-hosted onboarding, where the pro adds identity and bank details. '
              'Stripe then reports the account status back through the webhook.',
            ),
            actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Got it'))],
          ),
        );
      } else {
        await launchUrl(link, mode: LaunchMode.externalApplication);
      }
    } on BackendException catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pro = ref.watch(proProvider(widget.proId)).value;
    final payouts = ref.watch(payoutsProvider(widget.proId)).value ?? const [];
    final ready = pro?.chargesEnabled == true && pro?.payoutsEnabled == true;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionTitle('Payouts'),
        NoteBox(
          icon: ready ? Icons.verified_outlined : Icons.pending_outlined,
          title: ready ? 'Stripe account active' : 'Payout setup not finished',
          body: ready
              ? 'Customers can book you, and earnings go to your bank automatically, minus the 10% Handy fee.'
              : 'Add your details with Stripe so customers can book you and you can get paid.',
          tone: ready ? NoteTone.success : NoteTone.warning,
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: _busy ? null : _openStripe,
          icon: const Icon(Icons.open_in_new),
          label: Text(ready ? 'Manage payout details' : 'Continue setup with Stripe'),
        ),
        const SizedBox(height: 16),
        if (payouts.isNotEmpty)
          Card(
            child: Column(
              children: [
                for (final (i, p) in payouts.indexed) ...[
                  if (i > 0) const Divider(),
                  ListTile(
                    leading: Icon(
                      p.status == 'paid' ? Icons.check_circle_outline : Icons.error_outline,
                      color: p.status == 'paid' ? context.colors.success : context.colors.danger,
                    ),
                    title: Text(p.amount.format(), style: context.text.titleSmall),
                    subtitle: Text(
                      '${p.status == 'paid' ? 'Arrived' : 'Failed'} ${MaterialLocalizations.of(context).formatMediumDate(p.arrivalDate)}',
                      style: context.text.bodySmall,
                    ),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}
