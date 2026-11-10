class SavedSignatureModel {
  final String id;
  final String title;
  final String signatureType;
  final String imageData;
  final bool isDefault;
  final DateTime createdAt;

  SavedSignatureModel({
    required this.id,
    required this.title,
    required this.signatureType,
    required this.imageData,
    required this.isDefault,
    required this.createdAt,
  });

  factory SavedSignatureModel.fromJson(Map<String, dynamic> json) {
    return SavedSignatureModel(
      id: json['id'] as String? ?? '',
      title: json['title'] as String? ?? 'Signature',
      signatureType: json['signatureType'] as String? ?? 'DRAWN',
      imageData: json['imageData'] as String? ?? '',
      isDefault: json['isDefault'] as bool? ?? false,
      createdAt: json['createdAt'] != null
          ? DateTime.tryParse(json['createdAt'].toString()) ?? DateTime.now()
          : DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'title': title,
      'signatureType': signatureType,
      'imageData': imageData,
      'isDefault': isDefault,
      'createdAt': createdAt.toIso8601String(),
    };
  }
}
