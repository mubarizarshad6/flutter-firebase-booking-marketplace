import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/models.dart';
import '../../domain/slot_engine.dart';
import '../../state/providers.dart';
import '../../ui/format.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';

final _categoryFilter = NotifierProvider<_Filter, Category?>(_Filter.new);

class _Filter extends Notifier<Category?> {
  @override
  Category? build() => null;
  void set(Category? value) => state = value;
}

class DiscoverScreen extends ConsumerWidget {
  const DiscoverScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(userProvider).value;
    final filter = ref.watch(_categoryFilter);
    final pros = ref.watch(prosProvider);

    return Scaffold(
      body: SafeArea(
        child: Constrained(
          child: CustomScrollView(
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Hi ${user?.displayName.split(' ').first ?? 'there'}',
                        style: context.text.bodyLarge?.copyWith(color: context.colors.muted),
                      ),
                      const SizedBox(height: 2),
                      Semantics(container: true, header: true, child: Text('Book a local pro', style: context.text.displaySmall)),
                      const SizedBox(height: 6),
                      Text(
                        'Pay securely in the app. Your card is only charged when the job is done.',
                        style: context.text.bodyMedium?.copyWith(color: context.colors.muted),
                      ),
                      const SizedBox(height: 18),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            _FilterChip(label: 'All', selected: filter == null, onTap: () => ref.read(_categoryFilter.notifier).set(null)),
                            for (final c in Category.values)
                              _FilterChip(
                                label: c.label,
                                icon: categoryStyle(context, c).icon,
                                selected: filter == c,
                                onTap: () => ref.read(_categoryFilter.notifier).set(filter == c ? null : c),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              pros.when(
                loading: () => const SliverFillRemaining(child: Center(child: CircularProgressIndicator())),
                error: (e, _) => SliverToBoxAdapter(
                  child: EmptyState(icon: Icons.cloud_off, title: 'Could not load pros', body: '$e'),
                ),
                data: (all) {
                  final list = all.where((p) => filter == null || p.category == filter).where((p) => p.bookable).toList()
                    ..sort((a, b) => (b.rating ?? 0).compareTo(a.rating ?? 0));
                  if (list.isEmpty) {
                    return const SliverToBoxAdapter(
                      child: EmptyState(icon: Icons.search_off, title: 'No pros here yet', body: 'Try another category.'),
                    );
                  }
                  return SliverPadding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                    sliver: SliverList.separated(
                      itemCount: list.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 12),
                      itemBuilder: (_, i) => _ProCard(pro: list[i]),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({required this.label, required this.selected, required this.onTap, this.icon});

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: FilterChip(
      label: Text(label),
      avatar: icon == null ? null : Icon(icon, size: 18, color: selected ? context.scheme.onPrimary : context.scheme.onSurface),
      selected: selected,
      showCheckmark: false,
      onSelected: (_) => onTap(),
      labelStyle: context.text.labelMedium?.copyWith(color: selected ? context.scheme.onPrimary : context.scheme.onSurface),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
    ),
  );
}

class _ProCard extends ConsumerWidget {
  const _ProCard({required this.pro});

  final Pro pro;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(clockProvider)();
    final busy = ref.watch(busyProvider(pro.id)).value ?? const [];
    final shortest = pro.services.reduce((a, b) => a.durationMinutes <= b.durationMinutes ? a : b);
    final next = availableSlots(
      weeklyHours: pro.weeklyHours,
      timeZone: pro.timeZone,
      durationMinutes: shortest.durationMinutes,
      now: now,
      busy: [...busy, ...pro.timeOff],
    );

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push('/pro/${pro.id}'),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ProAvatar(pro: pro),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text(pro.name, style: context.text.titleMedium)),
                        RatingLabel(pro: pro),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      pro.headline,
                      style: context.text.bodyMedium?.copyWith(color: context.colors.muted),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Text('From ${pro.fromPrice.format(showCents: false)}', style: context.text.labelLarge),
                        const SizedBox(width: 12),
                        Expanded(
                          child: next.isNotEmpty
                              ? Row(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    Icon(Icons.schedule, size: 15, color: context.scheme.primary),
                                    const SizedBox(width: 4),
                                    Flexible(
                                      child: Text(
                                        'Next ${dayOf(next.first, pro.timeZone).split(',').first} ${timeOf(next.first, pro.timeZone)}',
                                        style: context.text.labelMedium?.copyWith(color: context.scheme.primary),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                )
                              : Text(
                                  'Fully booked this week',
                                  style: context.text.bodySmall,
                                  textAlign: TextAlign.end,
                                  overflow: TextOverflow.ellipsis,
                                ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
