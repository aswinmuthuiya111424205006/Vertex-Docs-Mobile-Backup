import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

import '../../../core/network/api_client.dart';
import '../../../core/constants/api_endpoints.dart';

/// Service managing native Google Play Billing & Apple App Store in-app purchases.
class InAppPurchaseService {
  static final InAppPurchase _iap = InAppPurchase.instance;
  static StreamSubscription<List<PurchaseDetails>>? _subscription;

  static const String monthlySubscriptionId = 'vertex_docs_pro_monthly';
  static const String yearlySubscriptionId = 'vertex_docs_pro_yearly';
  static const Set<String> _productIds = {
    monthlySubscriptionId,
    yearlySubscriptionId,
  };

  static bool _isAvailable = false;
  static List<ProductDetails> _products = [];

  static bool get isAvailable => _isAvailable;
  static List<ProductDetails> get products => _products;

  /// Initializes StoreKit / Google Play Billing connection and loads products
  static Future<void> initialize({
    Function(PurchaseDetails)? onPurchaseSuccess,
    Function(String error)? onPurchaseError,
  }) async {
    _isAvailable = await _iap.isAvailable();
    if (!_isAvailable) {
      if (kDebugMode) {
        debugPrint(
          '[InAppPurchaseService] In-app billing not available on this device',
        );
      }
      return;
    }

    // Listen to purchase stream
    _subscription = _iap.purchaseStream.listen(
      (purchaseDetailsList) {
        _handlePurchaseUpdates(
          purchaseDetailsList,
          onPurchaseSuccess: onPurchaseSuccess,
          onPurchaseError: onPurchaseError,
        );
      },
      onDone: () => _subscription?.cancel(),
      onError: (error) {
        if (kDebugMode) {
          debugPrint('[InAppPurchaseService] Purchase stream error: $error');
        }
        onPurchaseError?.call(error.toString());
      },
    );

    await loadProducts();
  }

  /// Queries the active store catalog for subscription products
  static Future<List<ProductDetails>> loadProducts() async {
    if (!_isAvailable) return [];
    try {
      final ProductDetailsResponse response = await _iap.queryProductDetails(
        _productIds,
      );

      if (response.error != null) {
        if (kDebugMode) {
          debugPrint('[InAppPurchaseService] Query error: ${response.error}');
        }
        return [];
      }

      _products = response.productDetails;
      return _products;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[InAppPurchaseService] Failed to load products: $e');
      }
      return [];
    }
  }

  /// Launches native store payment sheet for the selected product
  static Future<bool> buyProduct(ProductDetails product) async {
    if (!_isAvailable) return false;

    final purchaseParam = PurchaseParam(productDetails: product);
    try {
      // Subscriptions use buyNonConsumable
      return await _iap.buyNonConsumable(purchaseParam: purchaseParam);
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[InAppPurchaseService] Buy error: $e');
      }
      return false;
    }
  }

  /// Restores previous active store purchases (required by Apple App Store review)
  static Future<void> restorePurchases() async {
    if (!_isAvailable) return;
    try {
      await _iap.restorePurchases();
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[InAppPurchaseService] Restore purchases failed: $e');
      }
    }
  }

  static Future<void> _handlePurchaseUpdates(
    List<PurchaseDetails> purchaseDetailsList, {
    Function(PurchaseDetails)? onPurchaseSuccess,
    Function(String error)? onPurchaseError,
  }) async {
    for (final purchaseDetails in purchaseDetailsList) {
      if (purchaseDetails.status == PurchaseStatus.pending) {
        // Transaction is being processed by the store
      } else if (purchaseDetails.status == PurchaseStatus.error) {
        onPurchaseError?.call(
          purchaseDetails.error?.message ?? 'Purchase failed at store level',
        );
      } else if (purchaseDetails.status == PurchaseStatus.purchased ||
          purchaseDetails.status == PurchaseStatus.restored) {
        // Send receipt to backend for cryptographic validation before granting access
        final verified = await _verifyWithBackend(purchaseDetails);
        if (verified) {
          onPurchaseSuccess?.call(purchaseDetails);
        } else {
          onPurchaseError?.call('Server could not verify store receipt.');
        }

        // Complete the pending purchase with Google Play / Apple StoreKit
        if (purchaseDetails.pendingCompletePurchase) {
          await _iap.completePurchase(purchaseDetails);
        }
      }
    }
  }

  static Future<bool> _verifyWithBackend(PurchaseDetails purchase) async {
    try {
      final res = await ApiClient.post(
        ApiEndpoints.subscriptionVerify,
        body: {
          'orderId': purchase.purchaseID ?? purchase.productID,
          'paymentId': purchase.verificationData.serverVerificationData,
          'signature': purchase.verificationData.localVerificationData,
          'sandboxVerification': false,
        },
      );
      return res is Map && res['success'] == true;
    } catch (e) {
      if (kDebugMode) {
        debugPrint(
          '[InAppPurchaseService] Backend receipt verification error: $e',
        );
      }
      return false;
    }
  }

  static void dispose() {
    _subscription?.cancel();
    _subscription = null;
  }
}
