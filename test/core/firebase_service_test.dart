import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartclothes/core/config/firebase_config.dart';
import 'package:smartclothes/core/services/firebase/firebase_service.dart';
import 'package:smartclothes/core/services/firebase/firestore_service.dart';
import 'package:smartclothes/core/services/firebase/storage_service.dart';

void main() {
  group('Firebase Infrastructure', () {
    test('FirebaseConfig isConfigured is false in unconfigured state', () {
      expect(FirebaseConfig.isConfigured, isFalse);
      expect(FirebaseConfig.currentPlatformOptions, isNull);
    });

    test('FirebaseService.isInitialized is false before initialization', () {
      expect(FirebaseService.isInitialized, isFalse);
    });

    test(
      'FirebaseService.initialize() safely skips initialization when unconfigured',
      () async {
        // Must complete normally without throwing or crashing
        await expectLater(FirebaseService.initialize(), completes);
        expect(FirebaseService.isInitialized, isFalse);
      },
    );

    test(
        'FirestoreService.instance returns null when Firebase is uninitialized',
        () {
      expect(FirestoreService.instance, isNull);
    });

    test('StorageService.instance returns null when Firebase is uninitialized',
        () {
      expect(StorageService.instance, isNull);
    });
  });

  // Commit #22: release builds get their Firebase project from build-time
  // values (--dart-define-from-file); nothing is stored in the repository.
  group('FirebaseConfig from build values', () {
    const complete = {
      'FIREBASE_PROJECT_ID': 'demo-project',
      'FIREBASE_MESSAGING_SENDER_ID': '123',
      'FIREBASE_STORAGE_BUCKET': 'demo-project.appspot.com',
      'FIREBASE_ANDROID_API_KEY': 'android-key',
      'FIREBASE_ANDROID_APP_ID': '1:123:android:abc',
      'FIREBASE_IOS_API_KEY': 'ios-key',
      'FIREBASE_IOS_APP_ID': '1:123:ios:abc',
      'FIREBASE_IOS_BUNDLE_ID': 'com.alibarantc.smartclothes',
    };

    test('a complete set gives each platform its own app', () {
      final android =
          FirebaseConfig.optionsFor(TargetPlatform.android, complete)!;
      expect(android.appId, '1:123:android:abc');
      expect(android.apiKey, 'android-key');
      expect(android.projectId, 'demo-project');
      expect(android.storageBucket, 'demo-project.appspot.com');
      final ios = FirebaseConfig.optionsFor(TargetPlatform.iOS, complete)!;
      expect(ios.appId, '1:123:ios:abc');
      expect(ios.iosBundleId, 'com.alibarantc.smartclothes');
    });

    test('a partial set never starts Firebase and names what is missing', () {
      final partial = {...complete}
        ..remove('FIREBASE_STORAGE_BUCKET')
        ..['FIREBASE_ANDROID_APP_ID'] = '  ';
      expect(
          FirebaseConfig.optionsFor(TargetPlatform.android, partial), isNull);
      expect(FirebaseConfig.missingKeysFor(TargetPlatform.android, partial),
          ['FIREBASE_STORAGE_BUCKET', 'FIREBASE_ANDROID_APP_ID']);
      // iOS only needs its own keys besides the shared ones.
      final iosOnly = {...complete}..remove('FIREBASE_ANDROID_API_KEY');
      expect(FirebaseConfig.optionsFor(TargetPlatform.iOS, iosOnly), isNotNull);
    });

    test('unsupported platforms stay unconfigured', () {
      expect(FirebaseConfig.optionsFor(TargetPlatform.linux, complete), isNull);
    });

    test('this test build has no Firebase values', () {
      expect(FirebaseConfig.missingKeys, isNotEmpty);
    });
  });
}
