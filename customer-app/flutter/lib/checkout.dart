import 'package:flutter_stripe/flutter_stripe.dart';
import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'cart.dart';
import 'shop.dart';
import 'theme.dart';

/// The customer closed Stripe's payment sheet without paying.
class PaymentCancelled implements Exception {
  const PaymentCancelled();
}

/// Places the order on the server and lets the customer pay with Stripe.
///
///  1. The server creates the order, reserves the stock and asks Stripe to
///     reserve the amount on the customer's card (nothing is charged yet).
///  2. Stripe's payment sheet opens: card, Apple Pay or Google Pay.
///  3. The server checks the result with Stripe.
///  4. The amount is charged only when the order is packed, so missing items
///     are never charged.
///
/// Closing the sheet drops the order and frees its stock.
Future<void> placeOrderAndPay(CartModel cart) async {
  final created = await Api.post('/v1/orders', {
    'customer': {'name': cart.customerName, 'phone': cart.customerPhone},
    'address': {
      'line': cart.addressLine,
      'area': cart.area,
      if (cart.lat != null && cart.lng != null) 'lat': cart.lat,
      if (cart.lat != null && cart.lng != null) 'lng': cart.lng,
    },
    'note': cart.riderNote,
    if (!cart.deliverNow)
      'slot': {
        'start': '${CartModel.days[cart.dayIndex]} ${CartModel.slots[cart.slotIndex].split('–').first.trim()}',
        'end': CartModel.slots[cart.slotIndex].split('–').last.trim(),
      },
    'items': [
      for (final line in cart.lines) {'productId': line.product.id, 'quantity': line.quantity},
    ],
  });

  final order = created['order'] as Map<String, dynamic>;
  final token = created['trackingToken'] as String;
  final id = order['id'] as int;
  final payment = created['payment'] as Map<String, dynamic>?;

  if (payment != null) {
    final publishableKey = payment['publishableKey'] as String?;
    if (publishableKey == null || publishableKey.isEmpty) {
      await _abandon(id, token);
      throw const ApiException('Payments are not set up in the shop yet.');
    }
    Stripe.publishableKey = publishableKey;
    if (Api.appleMerchantId.isNotEmpty) {
      Stripe.merchantIdentifier = Api.appleMerchantId;
    }
    try {
      await Stripe.instance.applySettings();
      await Stripe.instance.initPaymentSheet(
        paymentSheetParameters: SetupPaymentSheetParameters(
          paymentIntentClientSecret: payment['clientSecret'] as String,
          merchantDisplayName: Shop.name,
          applePay: Api.appleMerchantId.isEmpty ? null : const PaymentSheetApplePay(merchantCountryCode: Shop.country),
          googlePay: PaymentSheetGooglePay(
            merchantCountryCode: Shop.country,
            currencyCode: Shop.currency,
            testEnv: payment['testMode'] == true,
          ),
          style: ThemeMode.light,
          appearance: const PaymentSheetAppearance(
            colors: PaymentSheetAppearanceColors(primary: AppColors.brand),
          ),
        ),
      );
      await Stripe.instance.presentPaymentSheet();
    } on StripeException catch (error) {
      await _abandon(id, token);
      if (error.error.code == FailureCode.Canceled) {
        throw const PaymentCancelled();
      }
      throw ApiException(error.error.localizedMessage ?? error.error.message ?? 'The payment did not go through.');
    }
    final checked = await Api.post('/v1/orders/$id/payment', <String, dynamic>{}, trackingToken: token);
    final status = (checked['order'] as Map<String, dynamic>)['paymentStatus'];
    if (status != 'authorized' && status != 'paid') {
      await _abandon(id, token);
      throw const ApiException('The payment did not go through. Nothing was charged.');
    }
  }

  cart.placeOrder(code: order['code'] as String?, id: id, token: token, total: order['total'] as int?);
}

/// Drops an order that was not paid. Errors are ignored: the server drops
/// unpaid orders by itself after a while.
Future<void> _abandon(int id, String token) async {
  try {
    await Api.post('/v1/orders/$id/abandon', <String, dynamic>{}, trackingToken: token);
  } on Object {
    // see above
  }
}
