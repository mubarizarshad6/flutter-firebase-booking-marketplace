import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/backend.dart';
import '../../state/providers.dart';
import '../../ui/format.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';

class ProProfileScreen extends ConsumerStatefulWidget {
  const ProProfileScreen({super.key, required this.proId});

  final String proId;

  @override
  ConsumerState<ProProfileScreen> createState() => _ProProfileScreenState();
}

class _ProProfileScreenState extends ConsumerState<ProProfileScreen> {
  String? _serviceId;

  @override
  Widget build(BuildContext context) {
    final pro = ref.watch(proProvider(widget.proId)).value;
    final reviews = ref.watch(reviewsProvider(widget.proId)).value ?? const [];
    if (pro == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final selected = pro.service(_serviceId ?? '') ?? pro.services.first;
    final style = categoryStyle(context, pro.category);

    return Scaffold(
      appBar: AppBar(),
      body: Constrained(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 120),
          children: [
            Row(
              children: [
                ProAvatar(pro: pro, size: 72),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(container: true, header: true, child: Text(pro.name, style: context.text.headlineSmall)),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Icon(style.icon, size: 16, color: style.fg),
                          const SizedBox(width: 4),
                          Text(pro.category.label, style: context.text.labelMedium?.copyWith(color: style.fg)),
                          const SizedBox(width: 10),
                          Flexible(
                            child: Text(pro.city, style: context.text.bodySmall, overflow: TextOverflow.ellipsis),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      RatingLabel(pro: pro),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            Text(pro.bio, style: context.text.bodyLarge),
            const SizedBox(height: 24),
            const SectionTitle('Services'),
            Card(
              child: RadioGroup<String>(
                groupValue: selected.id,
                onChanged: (v) => setState(() => _serviceId = v),
                child: Column(
                  children: [
                    for (final (i, s) in pro.services.indexed) ...[
                      if (i > 0) const Divider(),
                      RadioListTile<String>(
                        value: s.id,
                        title: Text(s.name, style: context.text.titleSmall),
                        subtitle: Text(duration(s.durationMinutes), style: context.text.bodySmall),
                        secondary: Text(s.price.format(showCents: false), style: context.text.titleSmall),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),
            SectionTitle('Reviews', trailing: Text('${pro.ratingCount} total', style: context.text.bodySmall)),
            if (reviews.isEmpty)
              Text('No reviews yet.', style: context.text.bodyMedium?.copyWith(color: context.colors.muted))
            else
              for (final r in reviews.take(4)) _ReviewTile(review: r),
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
              onPressed: () => context.push('/pro/${pro.id}/book/${selected.id}'),
              child: Text('Choose a time for ${selected.name.toLowerCase()}'),
            ),
          ),
        ),
      ),
    );
  }
}

class _ReviewTile extends StatelessWidget {
  const _ReviewTile({required this.review});

  final Review review;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            for (var i = 0; i < 5; i++)
              Icon(i < review.rating ? Icons.star_rounded : Icons.star_outline_rounded, size: 16, color: context.colors.warning),
            const SizedBox(width: 8),
            Text('${review.customerName}, ${review.serviceName}', style: context.text.labelMedium),
          ],
        ),
        const SizedBox(height: 4),
        Text(review.text, style: context.text.bodyMedium),
      ],
    ),
  );
}
