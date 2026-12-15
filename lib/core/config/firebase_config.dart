import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

/// Central configuration manager for Firebase services.
///
/// No Firebase project values are stored in the repository. A build connects
/// to a project only when its values are passed at build time, for example:
///
/// ```sh
/// flutter build appbundle --release --dart-define-from-file=firebase.env.json
/// ```
///
/// `firebase.env.json` is git-ignored; `firebase.env.example.json` lists the
/// keys. Without them (or with only some of them) Firebase is not started and
/// the app keeps working in demo mode, while the sign-in screens explain that
/// cloud accounts are not set up in this build.
class FirebaseConfig {
  FirebaseConfig._();

  static const String _androidApiKey =
      String.fromEnvironment('FIREBASE_ANDROID_API_KEY');
  static const String _androidAppId =
      String.fromEnvironment('FIREBASE_ANDROID_APP_ID');
  static const String _iosApiKey =
      String.fromEnvironment('FIREBASE_IOS_API_KEY');
  static const String _iosAppId = String.fromEnvironment('FIREBASE_IOS_APP_ID');
  static const String _iosBundleId =
      String.fromEnvironment('FIREBASE_IOS_BUNDLE_ID');
  static const String _messagingSenderId =
      String.fromEnvironment('FIREBASE_MESSAGING_SENDER_ID');
  static const String _projectId =
      String.fromEnvironment('FIREBASE_PROJECT_ID');
  static const String _storageBucket =
      String.fromEnvironment('FIREBASE_STORAGE_BUCKET');

  static const Map<String, String> _buildValues = {
    'FIREBASE_ANDROID_API_KEY': _androidApiKey,
    'FIREBASE_ANDROID_APP_ID': _androidAppId,
    'FIREBASE_IOS_API_KEY': _iosApiKey,
    'FIREBASE_IOS_APP_ID': _iosAppId,
    'FIREBASE_IOS_BUNDLE_ID': _iosBundleId,
    'FIREBASE_MESSAGING_SENDER_ID': _messagingSenderId,
    'FIREBASE_PROJECT_ID': _projectId,
    'FIREBASE_STORAGE_BUCKET': _storageBucket,
  };

  /// Keys every platform needs (Auth, Firestore and Storage).
  static const List<String> sharedKeys = [
    'FIREBASE_MESSAGING_SENDER_ID',
    'FIREBASE_PROJECT_ID',
    'FIREBASE_STORAGE_BUCKET',
  ];

  /// Keys each platform needs in addition to [sharedKeys].
  static const Map<TargetPlatform, List<String>> platformKeys = {
    TargetPlatform.android: [
      'FIREBASE_ANDROID_API_KEY',
      'FIREBASE_ANDROID_APP_ID',
    ],
    TargetPlatform.iOS: [
      'FIREBASE_IOS_API_KEY',
      'FIREBASE_IOS_APP_ID',
      'FIREBASE_IOS_BUNDLE_ID',
    ],
  };

  /// Names (never values) of the keys this build is missing on [platform].
  /// An unsupported platform reports every key as missing.
  @visibleForTesting
  static List<String> missingKeysFor(
    TargetPlatform platform,
    Map<String, String> values,
  ) {
    final required = [...sharedKeys, ...?platformKeys[platform]];
    if (platformKeys[platform] == null) return required;
    return [
      for (final key in required)
        if ((values[key] ?? '').trim().isEmpty) key,
    ];
  }

  /// Options for [platform] from [values], or `null` when any required key
  /// is missing (a partly configured build never half-starts Firebase).
  @visibleForTesting
  static FirebaseOptions? optionsFor(
    TargetPlatform platform,
    Map<String, String> values,
  ) {
    if (missingKeysFor(platform, values).isNotEmpty) return null;
    String v(String key) => values[key]!.trim();
    return switch (platform) {
      TargetPlatform.android => FirebaseOptions(
          apiKey: v('FIREBASE_ANDROID_API_KEY'),
          appId: v('FIREBASE_ANDROID_APP_ID'),
          messagingSenderId: v('FIREBASE_MESSAGING_SENDER_ID'),
          projectId: v('FIREBASE_PROJECT_ID'),
          storageBucket: v('FIREBASE_STORAGE_BUCKET'),
        ),
      TargetPlatform.iOS => FirebaseOptions(
          apiKey: v('FIREBASE_IOS_API_KEY'),
          appId: v('FIREBASE_IOS_APP_ID'),
          messagingSenderId: v('FIREBASE_MESSAGING_SENDER_ID'),
          projectId: v('FIREBASE_PROJECT_ID'),
          storageBucket: v('FIREBASE_STORAGE_BUCKET'),
          iosBundleId: v('FIREBASE_IOS_BUNDLE_ID'),
        ),
      _ => null,
    };
  }

  static TargetPlatform? get _platform => kIsWeb ? null : defaultTargetPlatform;

  /// Returns [FirebaseOptions] for the current platform, or `null` when this
  /// build was not given a complete Firebase configuration.
  static FirebaseOptions? get currentPlatformOptions {
    final platform = _platform;
    if (platform == null) return null;
    return optionsFor(platform, _buildValues);
  }

  /// Names of the missing build values on this platform (for the log only).
  static List<String> get missingKeys {
    final platform = _platform;
    if (platform == null) return [...sharedKeys];
    return missingKeysFor(platform, _buildValues);
  }

  /// Whether a valid Firebase configuration is present.
  static bool get isConfigured => currentPlatformOptions != null;
}
