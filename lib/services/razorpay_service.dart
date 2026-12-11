import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:razorpay_flutter/razorpay_flutter.dart';
import 'package:version1/services/api_service.dart';
import 'package:version1/services/app_state.dart';

class RazorpayPaymentResult {
  final bool success;
  final String? message;
  final int? balance;
  final String? razorpayPaymentId;
  final String? razorpayOrderId;

  const RazorpayPaymentResult({
    required this.success,
    this.message,
    this.balance,
    this.razorpayPaymentId,
    this.razorpayOrderId,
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
      final effectiveOrderId = response.orderId ?? orderId;
      final paymentId = response.paymentId;
      try {
        final verifyRes = await ApiService.instance.verifyPayment(
          razorpayOrderId: effectiveOrderId,
          razorpayPaymentId: paymentId ?? '',
          razorpaySignature: response.signature ?? '',
        );
        if (verifyRes['success'] == true) {
          cleanup();
          await AppState.instance.syncWalletFromBackend();
          completer.complete(
            RazorpayPaymentResult(
              success: true,
              message: 'Payment verified!',
              balance: (verifyRes['balance'] as num?)?.toInt(),
              razorpayPaymentId: paymentId,
              razorpayOrderId: effectiveOrderId,
            ),
          );
        } else if (verifyRes['networkError'] == true) {
          final polled = await _pollOrderStatusUntilSettled(
            effectiveOrderId,
            paymentId,
            fallbackError: verifyRes['error']?.toString(),
          );
          cleanup();
          completer.complete(polled);
        } else {
          cleanup();
          completer.complete(
            RazorpayPaymentResult(
              success: false,
              message: verifyRes['error']?.toString() ?? 'Payment verification failed',
              razorpayPaymentId: paymentId,
              razorpayOrderId: effectiveOrderId,
            ),
          );
        }
      } catch (e) {
        final polled = await _pollOrderStatusUntilSettled(
          effectiveOrderId,
          paymentId,
          fallbackError: e.toString(),
        );
        cleanup();
        completer.complete(polled);
      }
    });

    razorpay.on(Razorpay.EVENT_PAYMENT_ERROR, (PaymentFailureResponse response) {
      cleanup();
      completer.complete(
        RazorpayPaymentResult(
          success: false,
          message: response.message ?? 'Payment cancelled or failed',
          razorpayOrderId: orderId,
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
        'email': AppState.instance.userEmail,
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

  static Future<RazorpayPaymentResult> _pollOrderStatusUntilSettled(
    String orderId,
    String? paymentId, {
    String? fallbackError,
  }) async {
    for (int attempt = 0; attempt < 3; attempt++) {
      await Future.delayed(const Duration(seconds: 2));
      try {
        final statusRes = await ApiService.instance.getPaymentOrderStatus(orderId);
        if (statusRes['success'] == true &&
            statusRes['status']?.toString().toUpperCase() == 'PAID') {
          await AppState.instance.syncWalletFromBackend();
          return RazorpayPaymentResult(
            success: true,
            message: 'Payment verified!',
            balance: (statusRes['balance'] as num?)?.toInt(),
            razorpayPaymentId: statusRes['razorpayPaymentId']?.toString() ?? paymentId,
            razorpayOrderId: orderId,
          );
        }
      } catch (_) {
        // Ignore transient polling errors and retry up to 3 attempts.
      }
    }
    return RazorpayPaymentResult(
      success: false,
      message: fallbackError ?? 'Payment verification failed',
      razorpayPaymentId: paymentId,
      razorpayOrderId: orderId,
    );
  }
}
