import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:version1/firebase_options.dart';
import 'package:version1/screens/splash_screen.dart';
import 'package:version1/services/app_state.dart';
import 'package:version1/services/call_notification_service.dart';
import 'package:version1/services/navigation_service.dart';
import 'package:version1/widgets/incoming_call_overlay.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    if (!kIsWeb) {
      FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
      await CallNotificationService.instance.init();
    }
  } catch (e) {
    if (kDebugMode) {
      debugPrint('Firebase init error: $e');
    }
  }
  runApp(const LinkUpApp());
}

class LinkUpApp extends StatefulWidget {
  const LinkUpApp({super.key});

  @override
  State<LinkUpApp> createState() => _LinkUpAppState();
}

class _LinkUpAppState extends State<LinkUpApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    AppState.instance.setAppForeground(state == AppLifecycleState.resumed);
    if (state == AppLifecycleState.resumed) {
      AppState.instance.refreshUnreadNotifications();
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: rootNavigatorKey,
      title: 'LinkUp',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        scaffoldBackgroundColor: Colors.white,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF007A78),
          primary: const Color(0xFF007A78),
        ),
        useMaterial3: true,
      ),
      home: const SplashScreen(),
      builder: (context, child) {
        return ListenableBuilder(
          listenable: AppState.instance,
          builder: (context, _) {
            final incoming = AppState.instance.incomingCall;
            return Stack(
              children: [
                ?child,
                if (incoming != null)
                  const Positioned.fill(
                    child: IncomingCallOverlay(),
                  ),
              ],
            );
          },
        );
      },
    );
  }
}
