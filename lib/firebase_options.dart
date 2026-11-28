import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

/// Default [FirebaseOptions] for LinkUp on Android, Web, and iOS.
class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      return web;
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      case TargetPlatform.iOS:
        return ios;
      default:
        return web;
    }
  }

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyAm_Jtdrw42RCkyEbep_rf1qXWd09arIyE',
    appId: '1:675437277662:web:99e319a61832a97592ad4f',
    messagingSenderId: '675437277662',
    projectId: 'linkup-b19f5',
    authDomain: 'linkup-b19f5.firebaseapp.com',
    storageBucket: 'linkup-b19f5.firebasestorage.app',
  );

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyAm_Jtdrw42RCkyEbep_rf1qXWd09arIyE',
    appId: '1:675437277662:android:99e319a61832a97592ad4f',
    messagingSenderId: '675437277662',
    projectId: 'linkup-b19f5',
    storageBucket: 'linkup-b19f5.firebasestorage.app',
  );

  static const FirebaseOptions ios = FirebaseOptions(
    apiKey: 'AIzaSyAm_Jtdrw42RCkyEbep_rf1qXWd09arIyE',
    appId: '1:675437277662:ios:99e319a61832a97592ad4f',
    messagingSenderId: '675437277662',
    projectId: 'linkup-b19f5',
    storageBucket: 'linkup-b19f5.firebasestorage.app',
    iosBundleId: 'com.example.version1',
  );
}
