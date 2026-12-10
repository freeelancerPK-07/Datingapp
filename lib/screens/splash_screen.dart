import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:version1/models/creator_model.dart';
import 'package:version1/screens/active_call_screen.dart';
import 'package:version1/screens/home_screen.dart';
import 'package:version1/screens/profile_setup_screen.dart';
import 'package:version1/screens/welcome_screen.dart';
import 'package:version1/services/api_service.dart';
import 'package:version1/services/app_state.dart';
import 'package:version1/services/call_notification_service.dart';
import 'package:version1/services/navigation_service.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _fadeController;
  late final Animation<double> _fadeAnimation;
  Timer? _navigationTimer;
  Future<void>? _probeFuture;
  bool _navigated = false;
  bool _precached = false;

  @override
  void initState() {
    super.initState();

    // Gentle fade-in entrance
    _fadeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 450),
    );

    _fadeAnimation = CurvedAnimation(
      parent: _fadeController,
      curve: Curves.easeOutCubic,
    );

    _fadeController.forward();

    // Probe backend immediately in parallel with splash animation
    _probeFuture = ApiService.instance.probeBackendUrl().catchError((_) => ApiService.instance.baseUrl);

    // Fast startup transition after 650ms fade
    _navigationTimer = Timer(const Duration(milliseconds: 650), () {
      _navigateToWelcome();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_precached) {
      _precached = true;
      // Pre-cache 2MB Welcome Screen background asset in RAM/GPU to eliminate transition lag
      precacheImage(const AssetImage('assets/images/skybound_together.png'), context);
      precacheImage(const AssetImage('assets/images/linkup_splash.png'), context);
    }
  }

  Future<void> _navigateToWelcome() async {
    _navigationTimer?.cancel();
    if (!mounted || _navigated) return;
    _navigated = true;

    try {
      await (_probeFuture ?? ApiService.instance.probeBackendUrl())
          .timeout(const Duration(seconds: 3));
    } catch (_) {}

    Widget targetScreen = const WelcomeScreen();

    try {
      const storage = FlutterSecureStorage(
        aOptions: AndroidOptions(
          resetOnError: true,
        ),
      );
      final token = await storage.read(key: 'user_token');
      final userId = await storage.read(key: 'user_id');
      final isCompletedStr = await storage.read(key: 'is_profile_completed');

      if (token != null && token.isNotEmpty && userId != null && userId.isNotEmpty) {
        ApiService.instance.setAuthToken(token);
        AppState.instance.setBackendUserId(userId);

        try {
          final meRes = await ApiService.instance.getMe(userId: userId).timeout(const Duration(seconds: 4));
          if (meRes['success'] == true && meRes['user'] != null) {
            final userMap = meRes['user'] as Map<String, dynamic>;
            bool isCompleted = meRes['isProfileCompleted'] == true || isCompletedStr == 'true';
            if (meRes['isProfileCompleted'] != null) {
              isCompleted = meRes['isProfileCompleted'] == true;
              await storage.write(key: 'is_profile_completed', value: isCompleted ? 'true' : 'false');
            }
            final profile = userMap['profile'] as Map<String, dynamic>?;
            if (profile != null) {
              AppState.instance.restoreUserProfileFromDb(profile);
            }
            if (userMap['isCreator'] == true) {
              AppState.instance.setCreatorStatus(true);
            }
            AppState.instance.setProfileCompleted(isCompleted);

            if (isCompleted) {
              AppState.instance.syncCreatorsFromBackend();
              AppState.instance.loadAppConfig();
              targetScreen = const HomeScreen();
            } else {
              targetScreen = const ProfileSetupScreen();
            }
          } else if (meRes['statusCode'] == 401 || meRes['statusCode'] == 404) {
            // User was deleted or token is invalid -> clear session and land on WelcomeScreen
            if (kDebugMode) {
              debugPrint('[SplashScreen] User not found or unauthorized (${meRes['statusCode']}). Resetting to WelcomeScreen.');
            }
            await storage.deleteAll();
            ApiService.instance.clearAuthToken();
            await AppState.instance.logout();
            targetScreen = const WelcomeScreen();
          } else {
            // Transient server/network error -> keep cached completion state
            if (isCompletedStr == 'true') {
              AppState.instance.syncCreatorsFromBackend();
              AppState.instance.loadAppConfig();
              targetScreen = const HomeScreen();
            } else {
              targetScreen = const WelcomeScreen();
            }
          }
        } catch (err) {
          if (kDebugMode) {
            debugPrint('[SplashScreen] Backend check error: $err');
          }
          if (isCompletedStr == 'true') {
            targetScreen = const HomeScreen();
          } else {
            targetScreen = const WelcomeScreen();
          }
        }
      } else {
        targetScreen = const WelcomeScreen();
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[SplashScreen] Auth check error: $e');
      }
      targetScreen = const WelcomeScreen();
    }

    if (!mounted) return;

    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        pageBuilder: (context, animation, secondaryAnimation) => targetScreen,
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          final curved = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
          );
          return FadeTransition(
            opacity: curved,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.98, end: 1.0).animate(curved),
              child: child,
            ),
          );
        },
        transitionDuration: const Duration(milliseconds: 400),
      ),
    );

    CallNotificationService.instance.isSplashCompleted = true;
    await CallNotificationService.instance.checkActiveCallkitOnColdStart();
    final pendingCall = CallNotificationService.instance.consumePendingAcceptedCall();
    if (pendingCall != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        rootNavigatorKey.currentState?.push(
          MaterialPageRoute(
            builder: (_) => ActiveCallScreen(
              creator: pendingCall['creator'] as CreatorModel,
              isVideoCall: pendingCall['isVideo'] == true,
              callId: pendingCall['callId']?.toString(),
              isCaller: false,
              initialDurationSeconds: pendingCall['remainingSeconds'] as int?,
              startedAt: pendingCall['startedAt'] as DateTime?,
              endsAt: pendingCall['endsAt'] as DateTime?,
              serverNow: pendingCall['serverNow'] as DateTime?,
              agoraAppId: pendingCall['agoraAppId']?.toString(),
              agoraChannel: pendingCall['agoraChannel']?.toString(),
              agoraToken: pendingCall['agoraToken']?.toString(),
            ),
          ),
        );
      });
    }
  }

  @override
  void dispose() {
    _navigationTimer?.cancel();
    _fadeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
        systemNavigationBarColor: Color(0xFFF8FEFB),
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
    );

    return Scaffold(
      backgroundColor: const Color(0xFFF8FEFB),
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _navigateToWelcome, // Tap anywhere to skip directly to WelcomeScreen
        child: FadeTransition(
          opacity: _fadeAnimation,
          child: SizedBox.expand(
            child: Image.asset(
              'assets/images/linkup_splash.png',
              fit: BoxFit.cover,
              errorBuilder: (context, error, stackTrace) => const Center(
                child: Text(
                  'LinkUp',
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w900,
                    color: Color(0xFF0F172A),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
