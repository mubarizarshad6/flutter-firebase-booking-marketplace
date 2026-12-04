import 'package:material_ui/material_ui.dart';

import '../domain/models.dart';
import 'theme.dart';

/// Rounded-square initials tile, tinted by category.
class ProAvatar extends StatelessWidget {
  const ProAvatar({super.key, required this.pro, this.size = 56});

  final Pro pro;
  final double size;

  @override
  Widget build(BuildContext context) {
    final s = categoryStyle(context, pro.category);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: s.bg, borderRadius: BorderRadius.circular(size * 0.3)),
      child: Text(
        pro.initials,
        style: TextStyle(fontFamily: 'Figtree', fontWeight: FontWeight.w700, fontSize: size * 0.36, color: s.fg, letterSpacing: -0.5),
      ),
    );
  }
}

class InitialsAvatar extends StatelessWidget {
  const InitialsAvatar({super.key, required this.name, this.size = 40});

  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final initials = name.split(' ').where((p) => p.isNotEmpty).take(2).map((p) => p[0]).join();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: context.colors.primarySoft, shape: BoxShape.circle),
      child: Text(initials, style: context.text.labelMedium?.copyWith(color: context.scheme.primary)),
    );
  }
}

/// "4.9 (47)" with a star, or "New" for pros without reviews.
class RatingLabel extends StatelessWidget {
  const RatingLabel({super.key, required this.pro});

  final Pro pro;

  @override
  Widget build(BuildContext context) {
    final rating = pro.rating;
    if (rating == null) return Text('New', style: context.text.labelMedium);
    // Not a container: this label merges into the card or header it sits in.
    return Semantics(
      label: '${rating.toStringAsFixed(1)} stars from ${pro.ratingCount} reviews',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.star_rounded, size: 17, color: context.colors.warning),
          const SizedBox(width: 3),
          Text(rating.toStringAsFixed(1), style: context.text.labelMedium),
          Text(' (${pro.ratingCount})', style: context.text.bodySmall),
        ],
      ),
    );
  }
}

String statusLabel(BookingStatus status, Role role) => switch (status) {
  BookingStatus.pendingPayment => 'Authorising card',
  BookingStatus.requested => role == Role.customer ? 'Waiting for the pro' : 'New request',
  BookingStatus.accepted => 'Confirmed',
  BookingStatus.declined => 'Declined',
  BookingStatus.cancelled => 'Cancelled',
  BookingStatus.completed => 'Completed',
  BookingStatus.paymentFailed => 'Payment failed',
};

class StatusChip extends StatelessWidget {
  const StatusChip({super.key, required this.status, required this.role});

  final BookingStatus status;
  final Role role;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final (bg, fg) = switch (status) {
      BookingStatus.requested || BookingStatus.pendingPayment => (c.warningSoft, c.warning),
      BookingStatus.accepted => (c.primarySoft, context.scheme.primary),
      BookingStatus.completed => (c.successSoft, c.success),
      _ => (c.dangerSoft, c.danger),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
      child: Text(statusLabel(status, role), style: context.text.labelSmall?.copyWith(color: fg)),
    );
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {super.key, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      children: [
        Expanded(
          child: Semantics(container: true, header: true, child: Text(title, style: context.text.titleMedium)),
        ),
        ?trailing,
      ],
    ),
  );
}

/// Left-bar notice used for policies, errors and confirmations.
class NoteBox extends StatelessWidget {
  const NoteBox({super.key, required this.icon, required this.title, this.body, this.tone = NoteTone.info});

  final IconData icon;
  final String title;
  final String? body;
  final NoteTone tone;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final (bg, fg) = switch (tone) {
      NoteTone.info => (c.primarySoft, context.scheme.primary),
      NoteTone.warning => (c.warningSoft, c.warning),
      NoteTone.danger => (c.dangerSoft, c.danger),
      NoteTone.success => (c.successSoft, c.success),
    };
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: Border(left: BorderSide(color: fg, width: 4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(icon, size: 19, color: fg),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: context.text.titleSmall?.copyWith(color: fg)),
                if (body != null) ...[const SizedBox(height: 2), Text(body!, style: context.text.bodyMedium)],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

enum NoteTone { info, warning, danger, success }

/// Label on the left, value on the right; used in price breakdowns.
class LineItem extends StatelessWidget {
  const LineItem(this.label, this.value, {super.key, this.strong = false, this.muted = false});

  final String label;
  final String value;
  final bool strong;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final style = strong ? context.text.titleSmall : (muted ? context.text.bodySmall : context.text.bodyMedium);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Text(label, style: style)),
          const SizedBox(width: 12),
          // Short amounts sit on the right edge; long values (a date range) wrap there too.
          Flexible(
            child: Align(
              alignment: Alignment.centerRight,
              child: Text(value, style: style, textAlign: TextAlign.end),
            ),
          ),
        ],
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, required this.body, this.action});

  final IconData icon;
  final String title;
  final String body;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 24),
    child: Column(
      children: [
        Icon(icon, size: 34, color: context.colors.muted),
        const SizedBox(height: 12),
        Text(title, style: context.text.titleMedium, textAlign: TextAlign.center),
        const SizedBox(height: 4),
        Text(
          body,
          style: context.text.bodyMedium?.copyWith(color: context.colors.muted),
          textAlign: TextAlign.center,
        ),
        if (action != null) ...[const SizedBox(height: 16), action!],
      ],
    ),
  );
}

/// Keeps content readable on tablets and the web. Takes only the height its
/// child needs, so it also works inside bottom bars (which get the full screen
/// height to work with).
class Constrained extends StatelessWidget {
  const Constrained({super.key, required this.child, this.maxWidth = 640});

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    heightFactor: 1,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: child,
    ),
  );
}

void showError(BuildContext context, Object error) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.toString())));
}
