import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:medicine_schedule/services/notification_service.dart';

final FlutterLocalNotificationsPlugin _localNotificationsPlugin =
    FlutterLocalNotificationsPlugin();

Future<void> _showLocalNotification(RemoteMessage message, {int? id}) async {
  final int notifId =
      id ?? (DateTime.now().millisecondsSinceEpoch & 0x7FFFFFFF);

  const androidDetails = AndroidNotificationDetails(
    'medicine_channel_v2',
    'Medicine Notifications',
    channelDescription: 'Reminders for taking medicines on time',
    importance: Importance.max,
    priority: Priority.high,
  );

  final platformDetails = NotificationDetails(android: androidDetails);
  await _localNotificationsPlugin.show(
    notifId,
    message.notification?.title,
    message.notification?.body,
    platformDetails,
  );
}

Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  // background handler must be a top-level function
  final notificationService = NotificationService();
  // ensure notifications plugin is initialized in background
  await notificationService.initNotification();

  // If message contains notificationId, cancel scheduled alarm and any pending local notification
  final data = message.data;
  final nidStr = (data['notificationId'] ?? data['notificationid']) as String?;
  if (nidStr != null && nidStr.isNotEmpty) {
    final nid = int.tryParse(nidStr);
    if (nid != null) {
      await notificationService.markAsDeliveredByFCM(nid);
      await notificationService.cancelScheduledAlarm(nid);
      await notificationService.cancelNotification(nid);
      await _showLocalNotification(message, id: nid);
      return;
    }
  }

  await _showLocalNotification(message);
}

class MessagingService {
  final FirebaseMessaging _messaging = FirebaseMessaging.instance;
  String? _currentToken;

  Future<void> init() async {
    // initialize local notifications plugin for foreground/background
    const initializationSettingsAndroid = AndroidInitializationSettings(
      '@mipmap/ic_launcher',
    );
    const initializationSettings = InitializationSettings(
      android: initializationSettingsAndroid,
    );
    await _localNotificationsPlugin.initialize(initializationSettings);

    // Background handler
    FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);

    // Request permissions
    if (Platform.isIOS) {
      await _messaging.requestPermission(alert: true, badge: true, sound: true);
    }

    // Get token and save to Firestore
    final token = await _messaging.getToken();
    await _saveToken(token);

    // Listen for token refresh
    _messaging.onTokenRefresh.listen((newToken) async {
      await _handleTokenRefresh(newToken);
    });

    // Foreground messages
    FirebaseMessaging.onMessage.listen((RemoteMessage message) async {
      try {
        final data = message.data;
        final nidStr =
            (data['notificationId'] ?? data['notificationid']) as String?;
        if (nidStr != null && nidStr.isNotEmpty) {
          final nid = int.tryParse(nidStr);
          if (nid != null) {
            final notificationService = NotificationService();
            await notificationService.markAsDeliveredByFCM(nid);
            await notificationService.cancelScheduledAlarm(nid);
            await notificationService.cancelNotification(nid);
            await _showLocalNotification(message, id: nid);
            return;
          }
        }

        await _showLocalNotification(message);
      } catch (e) {
        // fallback to generic show
        await _showLocalNotification(message);
      }
    });
  }

  Future<void> _saveToken(String? token) async {
    if (token == null) return;
    _currentToken = token;
    final user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      final tokenRef = FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .collection('fcmTokens')
          .doc(token);
      await tokenRef.set({'createdAt': FieldValue.serverTimestamp()});
    }
  }

  Future<void> _handleTokenRefresh(String newToken) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      _currentToken = newToken;
      return;
    }

    try {
      if (_currentToken != null && _currentToken != newToken) {
        // remove old token doc
        await FirebaseFirestore.instance
            .collection('users')
            .doc(user.uid)
            .collection('fcmTokens')
            .doc(_currentToken)
            .delete();
      }
    } catch (e) {
      // ignore delete errors
    }

    await _saveToken(newToken);
  }

  Future<void> removeTokenOnSignOut() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || _currentToken == null) return;
    try {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .collection('fcmTokens')
          .doc(_currentToken)
          .delete();
    } catch (e) {
      // ignore
    }
  }
}
