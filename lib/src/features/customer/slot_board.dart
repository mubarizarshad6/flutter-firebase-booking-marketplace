import 'package:collection/collection.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../ui/format.dart';
import '../../ui/theme.dart';

/// The week as a strip of days with open-slot counts, then the chosen day's
/// times grouped into morning, afternoon and evening. Times are the pro's local time.
class SlotBoard extends StatefulWidget {
  const SlotBoard({super.key, required this.slots, required this.timeZone, required this.selected, required this.onSelected});

  final List<DateTime> slots;
  final String timeZone;
  final DateTime? selected;
  final ValueChanged<DateTime> onSelected;

  @override
  State<SlotBoard> createState() => _SlotBoardState();
}

class _SlotBoardState extends State<SlotBoard> {
  String? _day;

  String _key(DateTime utc) => DateFormat('yyyy-MM-dd').format(local(utc, widget.timeZone));

  @override
  Widget build(BuildContext context) {
    final byDay = groupBy(widget.slots, _key);
    final days = byDay.keys.toList();
    if (days.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Text('No open times in the next 7 days. Message the pro or try another service.', style: context.text.bodyMedium),
      );
    }
    final day = (_day != null && byDay.containsKey(_day)) ? _day! : (widget.selected != null ? _key(widget.selected!) : days.first);
    final times = byDay[day] ?? const [];
    final groups = groupBy(times, (DateTime t) {
      final h = local(t, widget.timeZone).hour;
      return h < 12 ? 'Morning' : (h < 17 ? 'Afternoon' : 'Evening');
    });

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 84,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: days.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (_, i) {
              final d = days[i];
              final first = byDay[d]!.first;
              final l = local(first, widget.timeZone);
              final active = d == day;
              final fg = active ? context.scheme.onPrimary : context.scheme.onSurface;
              return Semantics(
                container: true,
                button: true,
                selected: active,
                label: '${DateFormat('EEEE, MMMM d').format(l)}, ${byDay[d]!.length} times open',
                excludeSemantics: true,
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => setState(() => _day = d),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    width: 66,
                    decoration: BoxDecoration(
                      color: active ? context.scheme.primary : context.scheme.surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: active ? context.scheme.primary : context.colors.border),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(DateFormat('EEE').format(l), style: context.text.labelSmall?.copyWith(color: fg)),
                        Text('${l.day}', style: context.text.titleLarge?.copyWith(color: fg, height: 1.1)),
                        Text(
                          '${byDay[d]!.length} open',
                          style: context.text.labelSmall?.copyWith(color: active ? fg : context.colors.muted, fontWeight: FontWeight.w500),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 18),
        for (final entry in groups.entries) ...[
          Text(entry.key, style: context.text.labelMedium?.copyWith(color: context.colors.muted)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final t in entry.value)
                _TimeChip(label: timeOf(t, widget.timeZone), selected: widget.selected == t, onTap: () => widget.onSelected(t)),
            ],
          ),
          const SizedBox(height: 16),
        ],
      ],
    );
  }
}

class _TimeChip extends StatelessWidget {
  const _TimeChip({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: true,
    selected: selected,
    label: label,
    excludeSemantics: true,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        width: 98,
        padding: const EdgeInsets.symmetric(vertical: 12),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? context.scheme.primary : context.colors.primarySoft,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(label, style: context.text.labelLarge?.copyWith(color: selected ? context.scheme.onPrimary : context.scheme.primary)),
      ),
    ),
  );
}
