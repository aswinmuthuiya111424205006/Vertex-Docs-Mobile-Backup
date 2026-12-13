import 'package:flutter/material.dart';

import '../models/subscription_info_model.dart';
import '../models/subscription_plan_model.dart';
import '../models/subscription_transaction_model.dart';
import '../services/subscription_api_service.dart';

class SubscriptionProvider extends ChangeNotifier {
  List<SubscriptionPlanModel> _plans = [];
  SubscriptionInfoModel? _subscriptionInfo;
  List<SubscriptionTransactionModel> _transactions = [];
  SubscriptionPlanModel? _selectedPlan;

  bool _isLoading = false;
  bool _isProcessingPayment = false;
  String? _errorMessage;

  List<SubscriptionPlanModel> get plans => _plans;
  SubscriptionInfoModel? get subscriptionInfo => _subscriptionInfo;
  List<SubscriptionTransactionModel> get transactions => _transactions;
  SubscriptionPlanModel? get selectedPlan => _selectedPlan;
  bool get isLoading => _isLoading;
  bool get isProcessingPayment => _isProcessingPayment;
  String? get errorMessage => _errorMessage;

  bool get hasActivePro =>
      _subscriptionInfo != null &&
      _subscriptionInfo!.hasCloudAccess &&
      _subscriptionInfo!.isActive;

  bool get isExpired => _subscriptionInfo?.isExpired ?? false;

  SubscriptionProvider() {
    loadPlans();
    loadSubscription();
  }

  void selectPlan(SubscriptionPlanModel plan) {
    _selectedPlan = plan;
    notifyListeners();
  }

  /// Clears in-memory subscription and transaction state on logout
  void clear() {
    _subscriptionInfo = null;
    _transactions = [];
    _selectedPlan = null;
    _errorMessage = null;
    _isLoading = false;
    _isProcessingPayment = false;
    notifyListeners();
  }

  Future<void> loadPlans() async {
    try {
      _plans = await SubscriptionApiService.getPlans();
      if (_selectedPlan == null && _plans.isNotEmpty) {
        // Default select the popular Yearly plan or Monthly
        _selectedPlan = _plans.firstWhere(
          (p) => p.popular,
          orElse: () =>
              _plans.firstWhere((p) => !p.isFree, orElse: () => _plans.first),
        );
      }
      notifyListeners();
    } catch (_) {
      // Graceful fallback
    }
  }

  void setPlansForTesting(List<SubscriptionPlanModel> p) {
    _plans = p;
    if (p.isNotEmpty) {
      _selectedPlan = p.first;
    }
    notifyListeners();
  }

  Future<void> loadSubscription() async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      _subscriptionInfo = await SubscriptionApiService.getSubscription();
    } catch (e) {
      _errorMessage = e.toString();
      _subscriptionInfo = SubscriptionInfoModel.freeFallback();
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> loadHistory() async {
    try {
      _transactions = await SubscriptionApiService.getHistory();
      notifyListeners();
    } catch (_) {}
  }

  Future<CheckoutResponse?> initiateCheckout(String planId) async {
    _isProcessingPayment = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final response = await SubscriptionApiService.createCheckout(
        planId: planId,
      );
      return response;
    } catch (e) {
      _errorMessage = e.toString();
      return null;
    } finally {
      _isProcessingPayment = false;
      notifyListeners();
    }
  }

  Future<bool> verifyAndActivatePayment({
    required String orderId,
    required String paymentId,
    required String signature,
    bool sandboxVerification = false,
  }) async {
    _isProcessingPayment = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final updated = await SubscriptionApiService.verifyPayment(
        orderId: orderId,
        paymentId: paymentId,
        signature: signature,
        sandboxVerification: sandboxVerification,
      );
      _subscriptionInfo = updated;
      await loadHistory();
      return true;
    } catch (e) {
      _errorMessage = e.toString();
      return false;
    } finally {
      _isProcessingPayment = false;
      notifyListeners();
    }
  }

  Future<bool> cancelSubscription({String? reason}) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final updated = await SubscriptionApiService.cancelSubscription(
        reason: reason,
      );
      _subscriptionInfo = updated;
      return true;
    } catch (e) {
      _errorMessage = e.toString();
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }
}
