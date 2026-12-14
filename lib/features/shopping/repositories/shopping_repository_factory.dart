import 'package:smartclothes/features/auth/services/auth_service.dart';
import 'package:smartclothes/features/shopping/repositories/firestore_shopping_repository.dart';
import 'package:smartclothes/features/shopping/repositories/local_shopping_repository.dart';
import 'package:smartclothes/features/shopping/repositories/shopping_repository.dart';

/// Demo data stays on the device, signed-in users use Firestore.
class ShoppingRepositoryFactory {
  const ShoppingRepositoryFactory._();

  static ShoppingRepository forCurrentSession({AuthService? authService}) {
    final auth = authService ?? AuthService.instance;
    if (auth.isDemoMode.value) return const LocalShoppingRepository();
    if (auth.currentUser != null && auth.isFirebaseAvailable) {
      return const FirestoreShoppingRepository();
    }
    throw StateError('Alışveriş listesi için giriş yap veya demo modunu aç.');
  }
}
