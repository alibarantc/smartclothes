// In-app account deletion (App Store 5.1.1(v), Google Play): the password
// is checked first, all cloud data and photos are erased, then the account.
import 'dart:typed_data';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartclothes/features/account/presentation/delete_account_screen.dart';
import 'package:smartclothes/features/account/services/account_data_eraser.dart';
import 'package:smartclothes/features/auth/models/auth_result.dart';
import 'package:smartclothes/features/auth/services/auth_service.dart';
import 'package:smartclothes/features/profile/presentation/profile_screen.dart';
import 'package:smartclothes/features/wardrobe/services/wardrobe_image_store.dart';

class _Images implements WardrobeImageStore {
  final deleted = <String>[];

  @override
  Future<void> delete({required String ownerId, required String itemId}) async {
    deleted.add('$ownerId/$itemId');
  }

  @override
  Future<Uint8List?> read({required String ownerId, required String itemId}) =>
      Future.value(null);

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

class _Credential implements UserCredential {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _User implements User {
  _User({this.passwordOk = true});

  final bool passwordOk;
  final calls = <String>[];
  String? triedPassword;

  @override
  String get uid => 'alice';

  @override
  String? get email => 'alice@example.com';

  @override
  String? get displayName => 'Alice';

  @override
  Future<UserCredential> reauthenticateWithCredential(
      AuthCredential credential) async {
    calls.add('reauth');
    triedPassword = (credential as EmailAuthCredential).password;
    if (!passwordOk) {
      throw FirebaseAuthException(code: 'invalid-credential');
    }
    return _Credential();
  }

  @override
  Future<void> delete() async => calls.add('delete');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Auth implements FirebaseAuth {
  _Auth(this.user);

  final User? user;

  @override
  User? get currentUser => user;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('AccountDataEraser', () {
    late FakeFirebaseFirestore db;
    late _Images images;

    Future<void> seed(String uid) async {
      final u = db.collection('users').doc(uid);
      await u.collection('wardrobeItems').doc('top1').set({'id': 'top1'});
      await u.collection('wardrobeItems').doc('shoe1').set({'id': 'shoe1'});
      await u
          .collection('savedOutfits')
          .doc('o1')
          .set({'fingerprint': 'shoe1.top1'});
      await u
          .collection('savedOutfitKeys')
          .doc('fp-shoe1.top1')
          .set({'outfitId': 'o1'});
      // A key whose outfit is already gone (orphan).
      await u
          .collection('savedOutfitKeys')
          .doc('fp-x.y')
          .set({'outfitId': 'z'});
      await u
          .collection('wearHistory')
          .doc('w1')
          .set({'localDate': '2026-12-01', 'fingerprint': 'shoe1.top1'});
      await u
          .collection('wearKeys')
          .doc('w-2026-12-01-shoe1.top1')
          .set({'entryId': 'w1'});
      await u.collection('styleBoxWishlist').doc('belt').set({'ownerId': uid});
      await u.collection('styleBoxFeedback').doc('hat').set({'ownerId': uid});
      await u
          .collection('shoppingBudgets')
          .doc('2026-12')
          .set({'ownerId': uid});
      await u
          .collection('shoppingPreferences')
          .doc('default')
          .set({'ownerId': uid});
    }

    Future<int> count(String uid) async {
      var total = 0;
      for (final name in [
        'wardrobeItems',
        'savedOutfits',
        'savedOutfitKeys',
        'wearHistory',
        'wearKeys',
        'styleBoxWishlist',
        'styleBoxFeedback',
        'shoppingBudgets',
        'shoppingPreferences',
      ]) {
        total +=
            (await db.collection('users').doc(uid).collection(name).get()).size;
      }
      return total;
    }

    setUp(() async {
      db = FakeFirebaseFirestore();
      images = _Images();
      await seed('alice');
      await seed('bob');
    });

    test('erases every collection and photo of the account only', () async {
      expect(await count('alice'), 11);
      final eraser = AccountDataEraser(firestore: db, images: images);
      await eraser.eraseCloudData('alice');
      expect(await count('alice'), 0);
      expect(images.deleted.toSet(), {'alice/top1', 'alice/shoe1'});
      // Another account is untouched.
      expect(await count('bob'), 11);
    });

    test('running it again after a failure is safe', () async {
      final eraser = AccountDataEraser(firestore: db, images: images);
      await eraser.eraseCloudData('alice');
      await eraser.eraseCloudData('alice');
      expect(await count('alice'), 0);
    });

    test('an empty uid is refused', () {
      expect(
        () =>
            AccountDataEraser(firestore: db, images: images).eraseCloudData(''),
        throwsArgumentError,
      );
    });
  });

  test('local data of the account is removed, others stay', () async {
    SharedPreferences.setMockInitialValues({
      'smartclothes.preferences.v1.alice': 'x',
      'smartclothes.weather.v1.alice.city': 'x',
      'smartclothes.notifications.v1.alice': 'x',
      'smartclothes.preferences.v1.alice2': 'keep',
      'smartclothes.preferences.v1.demo': 'keep',
      'smartclothes.notifications.lastOwner': 'keep',
      'other.alice': 'keep',
    });
    await eraseLocalAccountData('alice');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys(), {
      'smartclothes.preferences.v1.alice2',
      'smartclothes.preferences.v1.demo',
      'smartclothes.notifications.lastOwner',
      'other.alice',
    });
  });

  group('AuthService.deleteAccount', () {
    test('wrong password: nothing is erased or deleted', () async {
      final user = _User(passwordOk: false);
      var erased = false;
      final result = await AuthService(firebaseAuth: _Auth(user)).deleteAccount(
        password: 'yanlis',
        eraseData: (_) async => erased = true,
      );
      expect(result.isSuccess, isFalse);
      expect(result.errorMessage, contains('Şifre hatalı'));
      expect(erased, isFalse);
      expect(user.calls, ['reauth']);
    });

    test('if erasing fails the account is kept', () async {
      final user = _User();
      final result = await AuthService(firebaseAuth: _Auth(user)).deleteAccount(
        password: 'dogru',
        eraseData: (_) async => throw StateError('offline'),
      );
      expect(result.isSuccess, isFalse);
      expect(result.errorMessage, contains('Hesabın silinmedi'));
      expect(user.calls, ['reauth']);
    });

    test('password → data → account, in this order', () async {
      final user = _User();
      final order = <String>[];
      final result = await AuthService(firebaseAuth: _Auth(user)).deleteAccount(
        password: 'dogru',
        eraseData: (uid) async {
          order.add('erase:$uid');
          user.calls.add('erase');
        },
      );
      expect(result.isSuccess, isTrue);
      expect(order, ['erase:alice']);
      expect(user.calls, ['reauth', 'erase', 'delete']);
      expect(user.triedPassword, 'dogru');
    });

    test('without Firebase or without a signed-in user nothing happens',
        () async {
      final offline = await AuthService().deleteAccount(
          password: 'x', eraseData: (_) async => fail('must not erase'));
      expect(offline.isConfigurationMissing, isTrue);
      final signedOut = await AuthService(firebaseAuth: _Auth(null))
          .deleteAccount(
              password: 'x', eraseData: (_) async => fail('must not erase'));
      expect(signedOut.isSuccess, isFalse);
    });
  });

  group('screens', () {
    tearDown(() => AuthService.instance = AuthService());

    testWidgets('profile offers deletion only to a signed-in account',
        (tester) async {
      AuthService.instance = AuthService(firebaseAuth: _Auth(_User()));
      await tester.pumpWidget(const MaterialApp(home: ProfileScreen()));
      await tester.pumpAndSettle();
      final tile = find.byKey(const ValueKey('profile-delete-account'));
      await tester.ensureVisible(tile);
      expect(tile, findsOneWidget);

      final demo = AuthService()..enterDemoMode();
      AuthService.instance = demo;
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(const MaterialApp(home: ProfileScreen()));
      await tester.pumpAndSettle();
      expect(tile, findsNothing);
    });

    testWidgets(
        'needs password and confirmation; shows errors; closes on '
        'success', (tester) async {
      final passwords = <String>[];
      var succeed = false;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () =>
                  Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => DeleteAccountScreen(
                  deleteAccount: (password) async {
                    passwords.add(password);
                    return succeed
                        ? AuthResult.success()
                        : AuthResult.failure(
                            'Şifre hatalı. Hesabın silinmedi.');
                  },
                ),
              )),
              child: const Text('aç'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('aç'));
      await tester.pumpAndSettle();

      final submit = find.byKey(const ValueKey('delete-account-submit'));
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pump();
      expect(passwords, isEmpty);

      await tester.enterText(
          find.descendant(
              of: find.byKey(const ValueKey('delete-account-password')),
              matching: find.byType(EditableText)),
          'sifre');
      await tester.tap(submit);
      await tester.pump();
      expect(passwords, isEmpty, reason: 'confirmation is required');

      await tester.tap(find.byKey(const ValueKey('delete-account-confirm')));
      await tester.pump();
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(passwords, ['sifre']);
      expect(
          find.byKey(const ValueKey('delete-account-error')), findsOneWidget);
      expect(find.byType(DeleteAccountScreen), findsOneWidget);

      succeed = true;
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(find.byType(DeleteAccountScreen), findsNothing);
      expect(find.text('Hesabın ve tüm verilerin silindi.'), findsOneWidget);
    });
  });
}
