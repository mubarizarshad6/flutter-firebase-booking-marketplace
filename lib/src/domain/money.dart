import 'package:intl/intl.dart';

/// Amounts are integer cents end to end, as Stripe expects. Never doubles.
extension type const Cents(int value) {
  static const zero = Cents(0);

  Cents operator +(Cents other) => Cents(value + other.value);
  Cents operator -(Cents other) => Cents(value - other.value);

  /// Percentage of this amount, rounded half up to the cent.
  Cents percent(int pct) => Cents((value * pct + 50) ~/ 100);

  String format({bool showCents = true}) {
    final f = NumberFormat.currency(locale: 'en_US', symbol: r'$', decimalDigits: showCents ? 2 : 0);
    return f.format(value / 100);
  }
}

/// Platform commission taken from every captured payment.
const platformFeePercent = 10;

Cents platformFee(Cents amount) => amount.percent(platformFeePercent);

/// What the pro receives after the platform fee.
Cents proEarnings(Cents amount) => amount - platformFee(amount);
