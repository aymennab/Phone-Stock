abstract final class InventoryFinancialCalculations {
  static int totalCost({
    required int purchasePrice,
    required int additionalExpenses,
  }) {
    return purchasePrice + additionalExpenses;
  }

  static int expectedMinimumMargin({
    required int minimumSellingPrice,
    required int purchasePrice,
    required int additionalExpenses,
  }) {
    return minimumSellingPrice -
        totalCost(
          purchasePrice: purchasePrice,
          additionalExpenses: additionalExpenses,
        );
  }

  static int expectedMaximumMargin({
    required int maximumSellingPrice,
    required int purchasePrice,
    required int additionalExpenses,
  }) {
    return maximumSellingPrice -
        totalCost(
          purchasePrice: purchasePrice,
          additionalExpenses: additionalExpenses,
        );
  }

  static int? realizedProfit({
    required int? actualSellingPrice,
    required int purchasePrice,
    required int additionalExpenses,
  }) {
    if (actualSellingPrice == null) return null;
    return actualSellingPrice -
        totalCost(
          purchasePrice: purchasePrice,
          additionalExpenses: additionalExpenses,
        );
  }
}
