import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:razorpay_flutter/razorpay_flutter.dart';
import 'package:version1/services/api_service.dart';
import 'package:version1/services/app_state.dart';

class RazorpayPaymentResult {
  final bool success;
  final String? message;
  final int? balance;

  const RazorpayPaymentResult({
    required this.success,
    this.message,
    this.balance,
  });
}

class RazorpayService {
  static Future<RazorpayPaymentResult> startPayment({
    String? packId,
    String? plan,
    String description = 'LinkUp Payment',
  }) async {
    final orderRes = await ApiService.instance.createPaymentOrder(
      packId: packId,
      plan: plan,
    );
    if (orderRes['success'] != true) {
      return RazorpayPaymentResult(
        success: false,
        message: orderRes['error']?.toString() ?? 'Could not create payment order',
      );
    }

    final keyId = orderRes['keyId']?.toString() ?? '';
    final orderId = orderRes['orderId']?.toString() ?? '';
    final amountPaise = (orderRes['amountPaise'] as num?)?.toInt() ?? 0;

    if (keyId.isEmpty || orderId.isEmpty || amountPaise <= 0) {
      return const RazorpayPaymentResult(
        success: false,
        message: 'Invalid order details from server',
      );
    }

    final completer = Completer<RazorpayPaymentResult>();
    final razorpay = Razorpay();

    void cleanup() {
      try {
        razorpay.clear();
      } catch (_) {}
    }

    razorpay.on(Razorpay.EVENT_PAYMENT_SUCCESS, (PaymentSuccessResponse response) async {
      try {
        final verifyRes = await ApiService.instance.verifyPayment(
          razorpayOrderId: response.orderId ?? orderId,
          razorpayPaymentId: response.paymentId ?? '',
          razorpaySignature: response.signature ?? '',
        );
        cleanup();
        if (verifyRes['success'] == true) {
          await AppState.instance.syncWalletFromBackend();
          completer.complete(
            RazorpayPaymentResult(
              success: true,
              message: 'Payment verified!',
              balance: (verifyRes['balance'] as num?)?.toInt(),
            ),
          );
        } else {
          completer.complete(
            RazorpayPaymentResult(
              success: false,
              message: verifyRes['error']?.toString() ?? 'Payment verification failed',
            ),
          );
        }
      } catch (e) {
        cleanup();
        completer.complete(RazorpayPaymentResult(success: false, message: e.toString()));
      }
    });

    razorpay.on(Razorpay.EVENT_PAYMENT_ERROR, (PaymentFailureResponse response) {
      cleanup();
      completer.complete(
        RazorpayPaymentResult(
          success: false,
          message: response.message ?? 'Payment cancelled or failed',
        ),
      );
    });

    razorpay.on(Razorpay.EVENT_EXTERNAL_WALLET, (ExternalWalletResponse response) {
      if (kDebugMode) {
        debugPrint('[Razorpay] External wallet: ${response.walletName}');
      }
    });

    final options = {
      'key': keyId,
      'amount': amountPaise,
      'order_id': orderId,
      'name': 'LinkUp',
      'description': description,
      'prefill': {
        'contact': AppState.instance.userPhone,
        'email': '',
      },
      'theme': {'color': '#007A78'},
    };

    try {
      razorpay.open(options);
    } catch (e) {
      cleanup();
      completer.complete(RazorpayPaymentResult(success: false, message: e.toString()));
    }

    return completer.future;
  }
}
