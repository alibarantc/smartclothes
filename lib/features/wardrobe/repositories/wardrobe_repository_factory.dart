import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/auth/services/auth_service.dart';
import 'package:smartclothes/features/wardrobe/repositories/firestore_wardrobe_repository.dart';
import 'package:smartclothes/features/wardrobe/repositories/local_wardrobe_repository.dart';
import 'package:smartclothes/features/wardrobe/repositories/wardrobe_repository.dart';

/// Choose an explicit persistence backend. Guest metadata stays on-device;
/// authenticated users use the Firestore repository.
class WardrobeRepositoryFactory {
  const WardrobeRepositoryFactory._();

  /// Tests and measurements can wrap the repository (e.g. to count reads).
  @visibleForTesting
  static WardrobeRepository Function()? debugOverride;

  static WardrobeRepository forCurrentSession({AuthService? authService}) {
    final override = debugOverride;
    if (override != null) return override();
    final auth = authService ?? AuthService.instance;
    if (auth.isDemoMode.value) {
      return const CoalescingWardrobeRepository(LocalWardrobeRepository());
    }
    if (auth.currentUser != null && auth.isFirebaseAvailable) {
      return const CoalescingWardrobeRepository(FirestoreWardrobeRepository());
    }
    throw StateError('Gardırop için giriş yap veya demo modunu aç.');
  }
}

/// Shares one in-flight [listItems] read between callers that ask for the
/// same owner's wardrobe on the same backend at the same time (the home,
/// wardrobe, outfits and reminder views all load it when the app opens).
///
/// Only a read that is still running is shared; a call after it finished
/// always reads again, so later edits are always seen. A save or delete made
/// through this repository detaches the running read first, so a caller that
/// writes and then lists never receives the older result. Every caller gets
/// its own list copy, so one caller sorting or filtering in place cannot
/// affect another. Reads are keyed by backend and owner: a different account
/// (or demo vs. signed in) never joins another account's read.
class CoalescingWardrobeRepository implements WardrobeRepository {
  const CoalescingWardrobeRepository(this.inner);

  final WardrobeRepository inner;

  static final Map<String, Future<List<ClothingItem>>> _inFlight = {};

  /// Reads currently shared (tests).
  @visibleForTesting
  static int get debugInFlightCount => _inFlight.length;

  String _key(String ownerId) => '${inner.runtimeType}\u0000$ownerId';

  @override
  Future<List<ClothingItem>> listItems(String ownerId) async {
    final key = _key(ownerId);
    var read = _inFlight[key];
    if (read == null) {
      final started = inner.listItems(ownerId);
      read = started;
      _inFlight[key] = started;
      unawaited(started.then<void>((_) {}, onError: (Object _) {}).whenComplete(
        () {
          if (identical(_inFlight[key], started)) _inFlight.remove(key);
        },
      ));
    }
    return List<ClothingItem>.of(await read);
  }

  @override
  Future<void> saveItem(ClothingItem item) async {
    _inFlight.remove(_key(item.ownerId));
    try {
      await inner.saveItem(item);
    } finally {
      _inFlight.remove(_key(item.ownerId));
    }
  }

  @override
  Future<void> deleteItem(String ownerId, String itemId) async {
    _inFlight.remove(_key(ownerId));
    try {
      await inner.deleteItem(ownerId, itemId);
    } finally {
      _inFlight.remove(_key(ownerId));
    }
  }
}
