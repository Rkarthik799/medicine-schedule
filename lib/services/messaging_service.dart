import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:medicine_schedule/firebase_options.dart';
import 'package:medicine_schedule/services/alarm_preferences.dart';
import 'package:medicine_schedule/services/notification_service.dart';

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Firebase.apps.isEmpty) {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  }
  await AlarmPreferences.instance.initialize();
  await NotificationService.instance.deliverRemote(message.data);
}

class MessagingService {
  MessagingService._();

  static final MessagingService instance = MessagingService._();
  factory MessagingService() => instance;

  final FirebaseMessaging _messaging = FirebaseMessaging.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;
  String? _currentToken;
  String? _tokenOwnerUid;
  StreamSubscription<String>? _tokenSubscription;
  StreamSubscription<User?>? _authSubscription;
  StreamSubscription<RemoteMessage>? _messageSubscription;
  StreamSubscription<RemoteMessage>? _openedSubscription;
  bool _initialized = false;

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    await NotificationService.instance.initNotification();
    await _messaging.requestPermission(alert: true, badge: true, sound: true);
    await _messaging.setForegroundNotificationPresentationOptions(
      alert: false,
      badge: false,
      sound: false,
    );

    _currentToken = await _messaging.getToken();
    await _saveCurrentTokenFor(_auth.currentUser);

    _tokenSubscription = _messaging.onTokenRefresh.listen(_handleTokenRefresh);
    _authSubscription = _auth.authStateChanges().listen(_handleAuthChange);
    _messageSubscription = FirebaseMessaging.onMessage.listen(
      (message) => NotificationService.instance.deliverRemote(message.data),
    );
    _openedSubscription = FirebaseMessaging.onMessageOpenedApp.listen(
      _handleNotificationOpen,
    );
    final initialMessage = await _messaging.getInitialMessage();
    if (initialMessage != null) {
      _handleNotificationOpen(initialMessage);
    }
  }

  Future<void> _handleAuthChange(User? user) async {
    if (user?.uid == _tokenOwnerUid) return;
    await _removeCurrentToken();
    await _saveCurrentTokenFor(user);
  }

  Future<void> _handleTokenRefresh(String newToken) async {
    await _removeCurrentToken();
    _currentToken = newToken;
    await _saveCurrentTokenFor(_auth.currentUser);
  }

  Future<void> removeTokenOnSignOut() async {
    await _removeCurrentToken();
    _tokenOwnerUid = null;
  }

  Future<void> _saveCurrentTokenFor(User? user) async {
    final token = _currentToken;
    if (user == null || token == null) return;
    await _tokenRef(user.uid, token).set({
      'token': token,
      'platform': defaultTargetPlatform.name,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    _tokenOwnerUid = user.uid;
  }

  Future<void> _removeCurrentToken() async {
    final uid = _tokenOwnerUid;
    final token = _currentToken;
    if (uid == null || token == null) return;
    try {
      await _tokenRef(uid, token).delete();
    } on FirebaseException {
      // A stale token is harmless and will also be pruned by the sender.
    }
    _tokenOwnerUid = null;
  }

  DocumentReference<Map<String, dynamic>> _tokenRef(String uid, String token) {
    return FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('fcmTokens')
        .doc(token);
  }

  void _handleNotificationOpen(RemoteMessage message) {
    debugPrint('Medicine notification opened: ${message.data}');
  }

  Future<void> dispose() async {
    await _tokenSubscription?.cancel();
    await _authSubscription?.cancel();
    await _messageSubscription?.cancel();
    await _openedSubscription?.cancel();
  }
}
