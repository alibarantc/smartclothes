import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartclothes/features/wardrobe/services/wardrobe_image_store.dart';

/// Erases everything a signed-in user stored in the cloud: every document
/// under `users/{uid}` and every garment photo in Storage.
///
/// The security rules guard some collections in pairs (a saved outfit and
/// its key, a wear record and its day key): each may only be deleted when
/// the other is gone after the same write. Those pairs are therefore deleted
/// together, one pair per batch — every pair costs a few `existsAfter()`
/// calls and a batch may use at most 20.
///
/// Safe to run again after a failure: documents already gone are skipped.
class AccountDataEraser {
  AccountDataEraser({
    required FirebaseFirestore firestore,
    required WardrobeImageStore images,
  })  : _firestore = firestore,
        _images = images;

  final FirebaseFirestore _firestore;
  final WardrobeImageStore _images;

  /// Collections without paired rules, deleted in plain batches.
  static const List<String> simpleCollections = [
    'styleBoxWishlist',
    'styleBoxFeedback',
    'shoppingBudgets',
  ];

  /// Writes per plain batch (Firestore allows 500).
  static const int batchSize = 400;

  /// Pair batches committed at the same time.
  static const int parallelPairs = 8;

  /// Lists always come from the server: an offline cache could be
  /// incomplete and leave data behind. Offline, the read fails and the
  /// account is kept.
  static const GetOptions _fromServer = GetOptions(source: Source.server);

  Future<void> eraseCloudData(String uid) async {
    if (uid.isEmpty) throw ArgumentError.value(uid, 'uid');
    final user = _firestore.collection('users').doc(uid);

    await _erasePaired(
      user.collection('savedOutfits'),
      user.collection('savedOutfitKeys'),
      (data) {
        final fingerprint = data['fingerprint'];
        return fingerprint is String && fingerprint.isNotEmpty
            ? 'fp-$fingerprint'
            : null;
      },
    );
    await _erasePaired(
      user.collection('wearHistory'),
      user.collection('wearKeys'),
      (data) {
        final date = data['localDate'];
        final fingerprint = data['fingerprint'];
        return date is String && fingerprint is String
            ? 'w-$date-$fingerprint'
            : null;
      },
    );

    for (final name in simpleCollections) {
      await _eraseAll(user.collection(name));
    }
    // Readable by ID only (the rules allow no listing here).
    await user.collection('shoppingPreferences').doc('default').delete();

    // Garments last: photos first, so a photo never outlives its record.
    final garments = await user.collection('wardrobeItems').get(_fromServer);
    for (final doc in garments.docs) {
      await _images.delete(ownerId: uid, itemId: doc.id);
    }
    await _deleteInBatches([for (final doc in garments.docs) doc.reference]);
  }

  Future<void> _erasePaired(
    CollectionReference<Map<String, dynamic>> records,
    CollectionReference<Map<String, dynamic>> keys,
    String? Function(Map<String, dynamic> data) keyIdOf,
  ) async {
    final recordDocs = (await records.get(_fromServer)).docs;
    final keyIds = {
      for (final doc in (await keys.get(_fromServer)).docs) doc.id,
    };

    final groups = <List<DocumentReference<Map<String, dynamic>>>>[];
    for (final record in recordDocs) {
      final keyId = keyIdOf(record.data());
      final group = <DocumentReference<Map<String, dynamic>>>[
        record.reference,
      ];
      if (keyId != null && keyIds.remove(keyId)) group.add(keys.doc(keyId));
      groups.add(group);
    }
    // Keys left without a record can be removed on their own.
    for (final keyId in keyIds) {
      groups.add([keys.doc(keyId)]);
    }

    for (var start = 0; start < groups.length; start += parallelPairs) {
      final end = (start + parallelPairs).clamp(0, groups.length);
      await Future.wait([
        for (final group in groups.sublist(start, end)) _commit(group),
      ]);
    }
  }

  Future<void> _eraseAll(CollectionReference<Map<String, dynamic>> c) async {
    final docs = (await c.get(_fromServer)).docs;
    await _deleteInBatches([for (final doc in docs) doc.reference]);
  }

  Future<void> _deleteInBatches(
    List<DocumentReference<Map<String, dynamic>>> refs,
  ) async {
    for (var start = 0; start < refs.length; start += batchSize) {
      final end = (start + batchSize).clamp(0, refs.length);
      await _commit(refs.sublist(start, end));
    }
  }

  Future<void> _commit(List<DocumentReference<Map<String, dynamic>>> refs) {
    final batch = _firestore.batch();
    for (final ref in refs) {
      batch.delete(ref);
    }
    return batch.commit();
  }
}

/// Removes what this device stored for [uid] (preferences, weather choice,
/// reminder settings, caches): every `smartclothes.` key that carries the
/// account's identity as a key segment. Other accounts and demo data stay.
Future<void> eraseLocalAccountData(String uid) async {
  if (uid.isEmpty) return;
  final prefs = await SharedPreferences.getInstance();
  final segment = '.${Uri.encodeComponent(uid)}';
  final owned = prefs.getKeys().where((key) =>
      key.startsWith('smartclothes.') &&
      (key.endsWith(segment) || key.contains('$segment.')));
  for (final key in owned.toList()) {
    await prefs.remove(key);
  }
}
