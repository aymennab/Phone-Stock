class ConflictPolicy {
  static const criticalFields = <String>{
    'status',
    'actual_selling_price_centimes',
    'purchase_price_centimes',
    'store_id',
  };

  static bool requiresExplicitReview(String fieldName) {
    return criticalFields.contains(fieldName);
  }
}
