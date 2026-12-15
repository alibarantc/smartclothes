import 'package:flutter/foundation.dart';
import 'package:smartclothes/features/auth/services/auth_service.dart';
import 'package:smartclothes/features/wear_history/repositories/firestore_wear_history_repository.dart';
import 'package:smartclothes/features/wear_history/repositories/local_wear_history_repository.dart';
import 'package:smartclothes/features/wear_history/repositories/wear_history_repository.dart';

/// Demo history stays on the device; signed-in users use Firestore.
class WearHistoryRepositoryFactory {
  const WearHistoryRepositoryFactory._();

  /// Tests and measurements can wrap the repository (e.g. to count reads).
  @visibleForTesting
  static WearHistoryRepository Function()? debugOverride;

  static WearHistoryRepository forCurrentSession({AuthService? authService}) {
    final override = debugOverride;
    if (override != null) return override();
    final auth = authService ?? AuthService.instance;
    if (auth.isDemoMode.value) return const LocalWearHistoryRepository();
    if (auth.currentUser != null && auth.isFirebaseAvailable) {
      return const FirestoreWearHistoryRepository();
    }
    throw StateError('Kullanım geçmişi için giriş yap veya demo modunu aç.');
  }
}
