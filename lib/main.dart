import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_stripe/flutter_stripe.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/data/latest_10y.dart' as tzdata;

import 'src/app.dart';
import 'src/data/backend.dart';
import 'src/data/demo/demo_backend.dart';
import 'src/data/firebase/firebase_backend.dart';
import 'src/data/firebase/push.dart';
import 'src/state/providers.dart';

/// Build-time configuration (`--dart-define-from-file=env.json`). Without a
/// Firebase project the app runs in demo mode with a local backend.
const _firebaseApiKey = String.fromEnvironment('FIREBASE_API_KEY');
const _firebaseProjectId = String.fromEnvironment('FIREBASE_PROJECT_ID');
const _stripeKey = String.fromEnvironment('STRIPE_PUBLISHABLE_KEY');
const _useEmulators = bool.fromEnvironment('USE_EMULATORS');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  tzdata.initializeTimeZones();

  // The end-to-end test drives the web build through the accessibility tree.
  if (const bool.fromEnvironment('E2E')) SemanticsBinding.instance.ensureSemantics();

  final Backend backend = _firebaseProjectId.isEmpty ? DemoBackend() : await _firebase();
  runApp(ProviderScope(overrides: [backendProvider.overrideWithValue(backend)], child: const HandyApp()));
}

Future<Backend> _firebase() async {
  await Firebase.initializeApp(
    options: const FirebaseOptions(
      apiKey: _firebaseApiKey,
      projectId: _firebaseProjectId,
      appId: String.fromEnvironment('FIREBASE_APP_ID'),
      messagingSenderId: String.fromEnvironment('FIREBASE_SENDER_ID'),
      storageBucket: String.fromEnvironment('FIREBASE_STORAGE_BUCKET'),
      authDomain: String.fromEnvironment('FIREBASE_AUTH_DOMAIN'),
    ),
  );
  if (_useEmulators) {
    final host = defaultTargetPlatform == TargetPlatform.android && !kIsWeb ? '10.0.2.2' : '127.0.0.1';
    FirebaseFirestore.instance.useFirestoreEmulator(host, 8080);
    await FirebaseAuth.instance.useAuthEmulator(host, 9099);
    FirebaseFunctions.instance.useFunctionsEmulator(host, 5001);
  }
  if (_stripeKey.isNotEmpty && !kIsWeb) {
    Stripe.publishableKey = _stripeKey;
    await Stripe.instance.applySettings();
  }

  final backend = FirebaseBackend();
  final push = PushService(onNotice: backend.showNotice, onOpenBooking: (id) => openedBooking.value = id);
  FirebaseAuth.instance.authStateChanges().listen((user) {
    if (user != null) push.start(user.uid);
  });
  return backend;
}
