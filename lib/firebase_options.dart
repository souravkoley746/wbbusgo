// ignore_for_file: type=lint
import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart' show defaultTargetPlatform, TargetPlatform;

/// PLACEHOLDER FILE — THIS WILL NOT WORK AS-IS.
///
/// This file cannot contain real Firebase API keys because those keys
/// belong to your own Firebase project. Generate the real version by
/// running, from the project root:
///
///   dart pub global activate flutterfire_cli
///   flutterfire configure
///
/// That command talks to YOUR Firebase account, lets you pick/create a
/// project, and overwrites this exact file with real, working values
/// for each platform you select (Android/iOS/Web/etc). See README.md
/// for the full step-by-step.
class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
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
    apiKey: 'AIzaSyBRlc7d8GUavzja72HkZ35cFlJexcaQlqI',
    appId: '1:957668255918:web:59d81c911f08de7fd0653f',
    messagingSenderId: '957668255918',
    projectId: 'west-bengal-smart-bus',
    authDomain: 'west-bengal-smart-bus.firebaseapp.com',
    storageBucket: 'west-bengal-smart-bus.firebasestorage.app',
    measurementId: 'G-5XHZSXPW7D',
  );

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyD-1YYyYPcEtPPDdoMDBehLWXqFkiD0wY4',
    appId: '1:957668255918:android:834810784173e4d3d0653f',
    messagingSenderId: '957668255918',
    projectId: 'west-bengal-smart-bus',
    storageBucket: 'west-bengal-smart-bus.firebasestorage.app',
  );
  static const FirebaseOptions ios = FirebaseOptions(
    apiKey: 'REPLACE_ME',
    appId: 'REPLACE_ME',
    messagingSenderId: 'REPLACE_ME',
    projectId: 'REPLACE_ME',
    storageBucket: 'REPLACE_ME',
    iosBundleId: 'com.wbsmartbus.app',
  );
}
