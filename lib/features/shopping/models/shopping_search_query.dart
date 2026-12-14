/// Search text the user saw (and may have edited) before opening a store.
/// Only these words are sent to the retailer.
class ShoppingSearchQuery {
  const ShoppingSearchQuery(this.text);

  static const int maxLength = 100;

  final String text;

  bool get isEmpty => text.trim().isEmpty;
}
