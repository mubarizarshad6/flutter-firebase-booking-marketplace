import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import '../backend.dart';

/// Push notifications with Firebase Cloud Messaging.
///
/// - Asks for permission when it is useful (after the first booking), not at launch.
/// - Registers the app instance with FCM and stores its Firebase Installation ID
///   under users/{uid}/devices/{fid}; the Cloud Functions send to every device
///   and delete the ones FCM no longer knows.
/// - Foreground messages become in-app banners; tapping a notification opens its booking.
class PushService {
  PushService({required this.onNotice, required this.onOpenBooking, FirebaseMessaging? messaging, FirebaseFirestore? firestore})
    : _messaging = messaging ?? FirebaseMessaging.instance,
      _db = firestore ?? FirebaseFirestore.instance;

  final void Function(Notice) onNotice;
  final void Function(String bookingId) onOpenBooking;
  final FirebaseMessaging _messaging;
  final FirebaseFirestore _db;
  final _subs = <StreamSubscription<Object?>>[];

  Future<void> start(String uid) async {
    _subs.add(
      FirebaseMessaging.onMessage.listen((m) {
        onNotice(
          Notice(title: m.notification?.title ?? 'Handy', body: m.notification?.body ?? '', bookingId: m.data['bookingId'] as String?),
        );
      }),
    );
    _subs.add(FirebaseMessaging.onMessageOpenedApp.listen(_open));
    final initial = await _messaging.getInitialMessage();
    if (initial != null) _open(initial);

    _subs.add(_messaging.onRegistered.listen((fid) => _store(uid, fid)));
    if ((await _messaging.getNotificationSettings()).authorizationStatus == AuthorizationStatus.authorized) {
      await _register();
    }
  }

  /// Call after a meaningful action, so the permission prompt has context.
  Future<bool> requestPermission(String uid) async {
    final settings = await _messaging.requestPermission();
    final granted =
        settings.authorizationStatus == AuthorizationStatus.authorized || settings.authorizationStatus == AuthorizationStatus.provisional;
    if (granted) await _register();
    return granted;
  }

  /// Registration completes asynchronously; onRegistered then delivers the FID.
  Future<void> _register() => _messaging.register(vapidKey: kIsWeb ? const String.fromEnvironment('FCM_VAPID_KEY') : null);

  Future<void> _store(String uid, String fid) => _db.doc('users/$uid/devices/$fid').set({
    'platform': kIsWeb ? 'web' : (defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android'),
    'updatedAt': FieldValue.serverTimestamp(),
  });

  void _open(RemoteMessage message) {
    final bookingId = message.data['bookingId'];
    if (bookingId is String) onOpenBooking(bookingId);
  }

  Future<void> dispose() async {
    for (final s in _subs) {
      await s.cancel();
    }
  }
}
