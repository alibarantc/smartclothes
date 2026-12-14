import 'package:smartclothes/features/auth/services/auth_service.dart';
import 'package:smartclothes/features/style_box/repositories/firestore_style_box_repository.dart';
import 'package:smartclothes/features/style_box/repositories/local_style_box_repository.dart';
import 'package:smartclothes/features/style_box/repositories/style_box_repository.dart';

/// Demo data stays on the device, signed-in users use Firestore.
class StyleBoxRepositoryFactory {
  const StyleBoxRepositoryFactory._();

  static StyleBoxRepository forCurrentSession({AuthService? authService}) {
    final auth = authService ?? AuthService.instance;
    if (auth.isDemoMode.value) return const LocalStyleBoxRepository();
    if (auth.currentUser != null && auth.isFirebaseAvailable) {
      return const FirestoreStyleBoxRepository();
    }
    throw StateError('Stil Kutusu için giriş yap veya demo modunu aç.');
  }
}
