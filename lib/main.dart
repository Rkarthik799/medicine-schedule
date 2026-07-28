import 'package:flutter/material.dart';
import 'package:medicine_schedule/services/notification_service.dart';
import 'package:android_alarm_manager_plus/android_alarm_manager_plus.dart';
import 'package:provider/provider.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:awesome_notifications/awesome_notifications.dart';
import 'screens/login_screen.dart';
import 'screens/home_screen.dart';

import 'providers/medicine_provider.dart';
import 'services/messaging_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  print("🟢 Flutter binding initialized");

  await Firebase.initializeApp();
  print("✅ Firebase initialized");

  try {
    // ✅ Initialize exact alarm manager
    await AndroidAlarmManager.initialize();
    print("✅ Android Alarm Manager initialized");

    // ✅ Initialize timezone for notifications
    tz.initializeTimeZones();

    // ✅ Initialize Awesome Notifications
    AwesomeNotifications().initialize(null, [
      NotificationChannel(
        channelKey: 'medicine_channel',
        channelName: 'Medicine Notifications',
        channelDescription: 'Channel for scheduled medicine reminders',
        importance: NotificationImportance.High,
        playSound: true,
        soundSource: 'resource://raw/medicine_alert',
      ),
    ], debug: true);

    print("✅ Awesome Notifications initialized");

    // ✅ Initialize local notification service (optional if using both)
    await NotificationService().initNotification();
    print("✅ NotificationService initialized");
  } catch (e) {
    print("❌ Initialization failed: $e");
  }

  // Initialize provider and data before starting the app
  final medicineProvider = MedicineProvider();
  await medicineProvider.init();

  // Initialize FCM messaging (register tokens and handlers)
  try {
    await MessagingService().init();
    print('✅ MessagingService initialized');
  } catch (e) {
    print('⚠️ MessagingService init failed: $e');
  }

  runApp(
    ChangeNotifierProvider.value(value: medicineProvider, child: const MyApp()),
  );
  print("🚀 App launched");
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    print("🎨 Building MyApp");
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Medicine Scheduler',
      theme: ThemeData(primarySwatch: Colors.blue),
      home: StreamBuilder<User?>(
        stream: FirebaseAuth.instance.authStateChanges(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.active) {
            final user = snapshot.data;
            if (user == null) {
              print("🛑 User not logged in, showing LoginScreen");
              return const LoginScreen();
            } else {
              print("✅ User logged in, showing HomeScreen");
              return const HomeScreen();
            }
          }
          // Loading indicator while checking auth state
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        },
      ),
    );
  }
}
