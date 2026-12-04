import 'package:flutter_stripe/flutter_stripe.dart';

import '../domain/money.dart';
import 'backend.dart';

enum PaymentOutcome { authorised, cancelled }

/// Authorises (holds) the price on the customer's card. Nothing is charged
/// until the pro completes the job, or a late cancellation fee applies.
abstract interface class PaymentGateway {
  Future<PaymentOutcome> authorise({required Checkout checkout, required Cents amount});
}

/// Stripe PaymentSheet: cards, Apple Pay and Google Pay, with 3-D Secure handled by Stripe.
/// The booking moves to "requested" when the webhook reports the authorisation.
class StripePaymentGateway implements PaymentGateway {
  @override
  Future<PaymentOutcome> authorise({required Checkout checkout, required Cents amount}) async {
    final secret = checkout.clientSecret;
    if (secret == null) return PaymentOutcome.authorised;
    await Stripe.instance.initPaymentSheet(
      paymentSheetParameters: SetupPaymentSheetParameters(
        paymentIntentClientSecret: secret,
        merchantDisplayName: 'Handy',
        applePay: const PaymentSheetApplePay(merchantCountryCode: 'US'),
        googlePay: const PaymentSheetGooglePay(merchantCountryCode: 'US', currencyCode: 'usd'),
      ),
    );
    try {
      await Stripe.instance.presentPaymentSheet();
      return PaymentOutcome.authorised;
    } on StripeException catch (e) {
      if (e.error.code == FailureCode.Canceled) return PaymentOutcome.cancelled;
      throw BackendException(e.error.localizedMessage ?? 'The card was not authorised');
    }
  }
}
