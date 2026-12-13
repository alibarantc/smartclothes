import 'package:smartclothes/features/auth/services/auth_service.dart';
import 'package:smartclothes/features/saved_outfits/repositories/firestore_saved_outfit_repository.dart';
import 'package:smartclothes/features/saved_outfits/repositories/local_saved_outfit_repository.dart';
import 'package:smartclothes/features/saved_outfits/repositories/saved_outfit_repository.dart';

/// Mirrors `WardrobeRepositoryFactory`: demo data stays on the device,
/// signed-in users use Firestore.
class SavedOutfitRepositoryFactory {
  const SavedOutfitRepositoryFactory._();

  static SavedOutfitRepository forCurrentSession({AuthService? authService}) {
    final auth = authService ?? AuthService.instance;
    if (auth.isDemoMode.value) return const LocalSavedOutfitRepository();
    if (auth.currentUser != null && auth.isFirebaseAvailable) {
      return const FirestoreSavedOutfitRepository();
    }
    throw StateError('Kombin kaydetmek için giriş yap veya demo modunu aç.');
  }
}
