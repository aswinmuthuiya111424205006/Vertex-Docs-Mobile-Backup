import 'package:flutter/material.dart';

import '../data/payment_api_service.dart';
import '../models/payment_model.dart';

class PaymentProvider extends ChangeNotifier {
  bool _isLoading = false;
  String? _errorMessage;
  PaymentOrderModel? _currentOrder;
  PaymentTransactionModel? _lastVerifiedPayment;
  List<PaymentTransactionModel> _history = [];

  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  PaymentOrderModel? get currentOrder => _currentOrder;
  PaymentTransactionModel? get lastVerifiedPayment => _lastVerifiedPayment;
  List<PaymentTransactionModel> get history => _history;

  void clearError() {
    _errorMessage = null;
    notifyListeners();
  }

  void setError(String message) {
    _errorMessage = message;
    notifyListeners();
  }

  /// Clears in-memory payment orders, transactions, and verification records on logout
  void clear() {
    _isLoading = false;
    _errorMessage = null;
    _currentOrder = null;
    _lastVerifiedPayment = null;
    _history = [];
    notifyListeners();
  }

  /// Initiates order creation on the backend.
  Future<PaymentOrderModel?> initiateOrder(String planId) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final order = await PaymentApiService.createOrder(planId: planId);
      _currentOrder = order;
      _isLoading = false;
      notifyListeners();
      return order;
    } catch (e) {
      _isLoading = false;
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      notifyListeners();
      return null;
    }
  }

  /// Verifies payment on the backend.
  /// NEVER marks payment successful based only on Flutter callbacks.
  Future<PaymentVerificationResultModel?> verifyPayment({
    required String orderId,
    required String paymentId,
    required String signature,
    bool sandboxVerification = false,
  }) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final result = await PaymentApiService.verifyPayment(
        orderId: orderId,
        paymentId: paymentId,
        signature: signature,
        sandboxVerification: sandboxVerification,
      );

      if (result.success && result.payment != null) {
        _lastVerifiedPayment = result.payment;
      }

      _isLoading = false;
      notifyListeners();
      return result;
    } catch (e) {
      _isLoading = false;
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      notifyListeners();
      return null;
    }
  }

  /// Loads payment transaction history for the authenticated user.
  Future<void> fetchHistory() async {
    _isLoading = true;
    notifyListeners();

    try {
      final items = await PaymentApiService.getHistory();
      _history = items;
      _isLoading = false;
      notifyListeners();
    } catch (e) {
      _isLoading = false;
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      notifyListeners();
    }
  }

  /// Fetches single payment detail for receipt view.
  Future<PaymentTransactionModel?> fetchPaymentById(String id) async {
    try {
      return await PaymentApiService.getPaymentById(id);
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      notifyListeners();
      return null;
    }
  }

  void resetOrder() {
    _currentOrder = null;
    _lastVerifiedPayment = null;
    _errorMessage = null;
    notifyListeners();
  }
}
