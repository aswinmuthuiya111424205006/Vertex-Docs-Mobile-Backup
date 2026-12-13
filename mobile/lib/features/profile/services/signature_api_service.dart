import '../../../core/constants/api_endpoints.dart';
import '../../../core/network/api_client.dart';
import '../models/saved_signature_model.dart';

class SignatureApiService {
  /// Lists all saved signatures for the authenticated user.
  static Future<List<SavedSignatureModel>> getSignatures() async {
    final response = await ApiClient.get(ApiEndpoints.signatures);
    if (response is Map<String, dynamic> && response['data'] is List) {
      return (response['data'] as List)
          .whereType<Map<String, dynamic>>()
          .map((item) => SavedSignatureModel.fromJson(item))
          .toList();
    }
    return [];
  }

  /// Creates and saves a new touch or image signature.
  static Future<SavedSignatureModel> createSignature({
    required String title,
    required String signatureType,
    required String imageData,
    bool isDefault = false,
  }) async {
    final body = {
      'title': title,
      'signatureType': signatureType,
      'imageData': imageData,
      'isDefault': isDefault,
    };

    final response = await ApiClient.post(ApiEndpoints.signatures, body: body);
    if (response is Map<String, dynamic> &&
        response['data'] is Map<String, dynamic>) {
      return SavedSignatureModel.fromJson(
        response['data'] as Map<String, dynamic>,
      );
    }
    throw Exception('Failed to save signature');
  }

  /// Updates signature title or default flag.
  static Future<SavedSignatureModel> updateSignature(
    String signatureId, {
    String? title,
    bool? isDefault,
  }) async {
    final body = <String, dynamic>{};
    if (title != null) body['title'] = title;
    if (isDefault != null) body['isDefault'] = isDefault;

    final response = await ApiClient.patch(
      ApiEndpoints.signature(signatureId),
      body: body,
    );
    if (response is Map<String, dynamic> &&
        response['data'] is Map<String, dynamic>) {
      return SavedSignatureModel.fromJson(
        response['data'] as Map<String, dynamic>,
      );
    }
    throw Exception('Failed to update signature');
  }

  /// Deletes a saved signature.
  static Future<void> deleteSignature(String signatureId) async {
    await ApiClient.delete(ApiEndpoints.signature(signatureId));
  }
}
