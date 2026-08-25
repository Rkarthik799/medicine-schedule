import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:medicine_schedule/firebase_options.dart';
import 'package:medicine_schedule/providers/medicine_provider.dart';
import 'package:medicine_schedule/services/alarm_preferences.dart';
import 'package:medicine_schedule/services/alarm_service.dart';
import 'package:medicine_schedule/services/messaging_service.dart';
import 'package:medicine_schedule/services/notification_service.dart';
import 'package:medicine_schedule/themes/app_theme.dart';
import 'package:medicine_schedule/widgets/app_logo.dart';
import 'package:provider/provider.dart';

import 'screens/login_screen.dart';
import 'screens/home_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
  await NotificationService.instance.initNotification();
  await AlarmPreferences.instance.initialize();
  await AlarmService.instance.updateSettings(AlarmPreferences.instance);

  final medicineProvider = MedicineProvider();
  await medicineProvider.init();
  await MessagingService.instance.init();

  runApp(
    ChangeNotifierProvider.value(value: medicineProvider, child: const MyApp()),
  );
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'MediCue',
      theme: AppTheme.light(),
      home: StreamBuilder<User?>(
        stream: FirebaseAuth.instance.authStateChanges(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.active) {
            final user = snapshot.data;
            if (user == null) {
              return const LoginScreen();
            } else {
              return const HomeScreen();
            }
          }
          return const Scaffold(
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppLogo(size: 68),
                  SizedBox(height: 22),
                  CircularProgressIndicator(strokeWidth: 3),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
