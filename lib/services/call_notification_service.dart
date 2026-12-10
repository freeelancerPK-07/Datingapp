import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_callkit_incoming/entities/entities.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:version1/firebase_options.dart';
import 'package:version1/models/creator_model.dart';
import 'package:version1/screens/active_call_screen.dart';
import 'package:version1/screens/creator_detail_screen.dart';
import 'package:version1/screens/creator_studio_screen.dart';
import 'package:version1/screens/liked_saved_screen.dart';
import 'package:version1/screens/user_dating_profile_screen.dart';
import 'package:version1/screens/wallet_screen.dart';
import 'package:version1/services/api_service.dart';
import 'package:version1/services/app_state.dart';
import 'package:version1/services/navigation_service.dart';

bool _isIncomingCallType(String type) {
  final lower = type.toLowerCase();
  return lower == 'incoming_call' || lower == 'creator_call_invite';
}

/// Top-level background FCM handler for incoming call ringing
/// when the app is in the background or terminated.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
    }
  } catch (e) {
    if (kDebugMode) {
      debugPrint('[FCM Background] Firebase init error: $e');
    }
  }

  final data = message.data;
  final type = data['type']?.toString() ?? '';
  if (_isIncomingCallType(type)) {
    await CallNotificationService.showNativeIncomingCall(data);
  } else if (type.toLowerCase() == 'call_cancel') {
    final callId = data['callId']?.toString() ?? '';
    try {
      if (callId.isNotEmpty) {
        await FlutterCallkitIncoming.endCall(callId);
      } else {
        await FlutterCallkitIncoming.endAllCalls();
      }
    } catch (_) {}
  }
}

class CallNotificationService {
  CallNotificationService._();
  static final CallNotificationService instance = CallNotificationService._();

  bool _initialized = false;
  bool isSplashCompleted = false;
  Map<String, dynamic>? _pendingAcceptedCall;
  String? _currentFcmToken;
  StreamSubscription<CallEvent?>? _callkitSub;
  StreamSubscription<String>? _tokenRefreshSub;

  Map<String, dynamic>? consumePendingAcceptedCall() {
    final pending = _pendingAcceptedCall;
    _pendingAcceptedCall = null;
    return pending;
  }

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;

    if (kIsWeb) {
      return;
    }

    try {
      final messaging = FirebaseMessaging.instance;

      // Foreground FCM messages -> show in-app IncomingCallOverlay or dismiss on cancel
      FirebaseMessaging.onMessage.listen((RemoteMessage message) {
        final data = message.data;
        final type = data['type']?.toString() ?? '';
        if (_isIncomingCallType(type)) {
          _deliverToInAppOverlay(data);
        } else if (type.toLowerCase() == 'call_cancel') {
          final callId = data['callId']?.toString() ?? '';
          if (callId.isNotEmpty) {
            AppState.instance.dismissIncomingCall(callId: callId);
            FlutterCallkitIncoming.endCall(callId).catchError((_) {});
          } else {
            AppState.instance.dismissIncomingCall();
            FlutterCallkitIncoming.endAllCalls().catchError((_) {});
          }
        } else {
          AppState.instance.refreshUnreadNotifications();
          final ctx = rootNavigatorKey.currentContext;
          if (ctx != null && ctx.mounted && type.toUpperCase() == 'CALL_REQUEST') {
            final title = message.notification?.title ?? 'New call request';
            final body = message.notification?.body ?? 'A member wants to video call you';
            ScaffoldMessenger.of(ctx).showSnackBar(
              SnackBar(
                behavior: SnackBarBehavior.floating,
                backgroundColor: const Color(0xFF0F2B32),
                duration: const Duration(seconds: 6),
                content: Text('$title: $body'),
                action: SnackBarAction(
                  label: 'Open Calls',
                  textColor: const Color(0xFF5EEAD4),
                  onPressed: () => _handleNotificationDeepLink(data),
                ),
              ),
            );
          }
        }
      });

      // Handle notification tap from background
      FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
        _handleNotificationDeepLink(message.data);
      });

      // Handle notification tap from cold start (killed)
      final initialMsg = await messaging.getInitialMessage();
      if (initialMsg != null) {
        Future.delayed(const Duration(milliseconds: 600), () {
          _handleNotificationDeepLink(initialMsg.data);
        });
      }

      // Handle token refresh automatically
      _tokenRefreshSub = messaging.onTokenRefresh.listen((newToken) {
        _currentFcmToken = newToken;
        final uid = AppState.instance.backendUserId;
        if (uid != null && uid.isNotEmpty && newToken.isNotEmpty) {
          ApiService.instance.registerDeviceToken(
            token: newToken,
            tzOffsetMinutes: DateTime.now().timeZoneOffset.inMinutes,
          );
        }
      });

      // Listen to CallKit Accept / Decline / Timeout actions from native OS screen
      _callkitSub = FlutterCallkitIncoming.onEvent.listen((CallEvent? event) {
        if (event == null) return;
        _handleCallkitEvent(event);
      });
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[CallNotificationService] Init error: $e');
      }
    }
  }

  Future<void> requestPermissionsAfterLogin() async {
    if (kIsWeb) return;
    try {
      await FirebaseMessaging.instance.requestPermission(
        alert: true,
        badge: true,
        sound: true,
        criticalAlert: true,
      );
      final canFullScreen = await FlutterCallkitIncoming.canUseFullScreenIntent();
      if (canFullScreen == false) {
        await FlutterCallkitIncoming.requestFullIntentPermission();
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[CallNotificationService] Permission check error: $e');
      }
    }
  }

  Future<void> registerTokenForUser(String userId) async {
    if (kIsWeb || userId.isEmpty) return;
    try {
      await requestPermissionsAfterLogin();
      final token = await FirebaseMessaging.instance.getToken();
      if (token != null && token.isNotEmpty) {
        _currentFcmToken = token;
        await ApiService.instance.registerDeviceToken(
          token: token,
          tzOffsetMinutes: DateTime.now().timeZoneOffset.inMinutes,
        );
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[CallNotificationService] Token sync error: $e');
      }
    }
  }

  Future<void> unregisterCurrentToken() async {
    final token = _currentFcmToken;
    _currentFcmToken = null;
    if (token != null && token.isNotEmpty) {
      await ApiService.instance.deleteDeviceToken(token);
    }
  }

  void _handleNotificationDeepLink(Map<String, dynamic> data) {
    final nav = rootNavigatorKey.currentState;
    if (nav == null) return;
    final type = (data['type']?.toString() ?? '').toUpperCase();
    final deepLink = data['deepLink']?.toString() ?? '';

    if (type == 'CALL_MISSED' || deepLink == 'missed_call') {
      nav.push(MaterialPageRoute(builder: (_) => const LikedSavedScreen(initialTabIndex: 2)));
    } else if (deepLink == 'creator_calls' || type == 'CALL_REQUEST') {
      nav.push(MaterialPageRoute(builder: (_) => const CreatorStudioScreen(initialTabIndex: 0)));
    } else if (type == 'PAYOUT_PAID' || type == 'PAYOUT_REJECTED' || deepLink == 'creator_payouts') {
      nav.push(MaterialPageRoute(builder: (_) => const CreatorStudioScreen()));
    } else if (type == 'LOW_BALANCE' || deepLink == 'wallet') {
      nav.push(MaterialPageRoute(builder: (_) => const WalletScreen()));
    } else if (type == 'FOLLOW' || deepLink == 'fan_profile') {
      final fanId = data['fanUserId']?.toString() ?? '';
      if (fanId.isNotEmpty) {
        nav.push(
          MaterialPageRoute(builder: (_) => UserDatingProfileScreen(fan: {'userId': fanId})),
        );
      } else {
        nav.push(MaterialPageRoute(builder: (_) => const LikedSavedScreen(initialTabIndex: 2)));
      }
    } else if (type == 'CREATOR_ONLINE' || deepLink == 'creator_detail') {
      final creatorId = data['creatorId']?.toString() ?? '';
      final matches = AppState.instance.allCreators.where((c) => c.id == creatorId).toList();
      if (matches.isNotEmpty) {
        nav.push(MaterialPageRoute(builder: (_) => CreatorDetailScreen(creator: matches.first)));
      } else {
        nav.push(MaterialPageRoute(builder: (_) => const LikedSavedScreen(initialTabIndex: 2)));
      }
    } else {
      nav.push(MaterialPageRoute(builder: (_) => const LikedSavedScreen(initialTabIndex: 2)));
    }
  }

  static Future<void> showNativeIncomingCall(Map<String, dynamic> data) async {
    if (kIsWeb) return;
    final callId = data['callId']?.toString() ?? 'call_${DateTime.now().millisecondsSinceEpoch}';
    final callerName = data['callerName']?.toString() ?? 'LinkUp Member';
    final callerAvatar = CreatorModel.sanitizeImageUrl(
      data['callerPhoto']?.toString() ?? data['callerAvatar']?.toString() ?? '',
    );
    final callType = data['callType']?.toString() ?? 'VIDEO';
    final isInvite = data['isInvite']?.toString() == 'true' ||
        data['type']?.toString() == 'CREATOR_CALL_INVITE';

    final params = CallKitParams(
      id: callId,
      nameCaller: callerName,
      appName: 'LinkUp',
      avatar: callerAvatar.isNotEmpty ? callerAvatar : null,
      handle: isInvite ? 'Invited you to a 1-on-1 Video Call' : 'Incoming video call',
      type: callType == 'VOICE' ? 0 : 1,
      duration: 30000,
      extra: Map<String, dynamic>.from(data),
      missedCallNotification: const NotificationParams(
        showNotification: false,
        isShowCallback: false,
      ),
      android: const AndroidParams(
        isCustomNotification: true,
        isShowLogo: false,
        ringtonePath: 'system_ringtone_default',
        backgroundColor: '#0F2B32',
        actionColor: '#007A78',
        textColor: '#FFFFFF',
        incomingCallNotificationChannelName: 'Incoming Calls',
        missedCallNotificationChannelName: 'Missed Calls',
        isShowFullLockedScreen: true,
        isFullScreen: true,
        textAccept: 'Accept',
        textDecline: 'Decline',
      ),
      ios: const IOSParams(
        iconName: 'AppIcon',
        handleType: 'generic',
        supportsVideo: true,
        maximumCallGroups: 1,
        maximumCallsPerCallGroup: 1,
        audioSessionMode: 'videoChat',
        ringtonePath: 'system_ringtone_default',
      ),
    );

    try {
      await FlutterCallkitIncoming.showCallkitIncoming(params);
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[CallNotificationService] showCallkitIncoming error: $e');
      }
    }
  }

  void _deliverToInAppOverlay(Map<String, dynamic> data) {
    final callId = data['callId']?.toString() ?? '';
    if (callId.isEmpty) return;

    AppState.instance.setIncomingCall({
      'callId': callId,
      'callType': data['callType']?.toString() ?? 'VIDEO',
      'ratePerMin': int.tryParse('${data['ratePerMin'] ?? 50}') ?? 50,
      'rateLabel': data['rateLabel']?.toString() ?? '',
      'readyToCall': data['readyToCall']?.toString() == 'true',
      'vibrate': data['vibrate']?.toString() != 'false',
      'agoraChannel': data['agoraChannel']?.toString() ?? '',
      'isCreatorInvite': data['isInvite']?.toString() == 'true' ||
          data['type']?.toString() == 'CREATOR_CALL_INVITE',
      'caller': {
        'id': data['callerId']?.toString() ?? 'caller',
        'name': data['callerName']?.toString() ?? 'LinkUp Member',
        'age': int.tryParse('${data['callerAge'] ?? 22}') ?? 22,
        'photoUrl': CreatorModel.sanitizeImageUrl(
          data['callerPhoto']?.toString() ?? data['callerAvatar']?.toString() ?? '',
        ),
      },
    });
  }

  Future<void> _restoreAuthFromStorage() async {
    if (AppState.instance.backendUserId != null) return;
    try {
      const storage = FlutterSecureStorage(aOptions: AndroidOptions(resetOnError: true));
      final token = await storage.read(key: 'user_token');
      final uid = await storage.read(key: 'user_id');
      if (token != null && token.isNotEmpty) {
        ApiService.instance.setAuthToken(token);
      }
      if (uid != null && uid.isNotEmpty) {
        AppState.instance.setBackendUserId(uid);
      }
    } catch (_) {}
  }

  Future<Map<String, dynamic>?> _acceptOrGetActiveCall(String callId) async {
    var res = await ApiService.instance.acceptCall(callId);
    if (res['success'] == true) return res;

    final statusRes = await ApiService.instance.getCallStatus(callId);
    final data = statusRes['data'];
    final st = (statusRes['status'] ?? (data is Map ? data['status'] : null))?.toString();
    if (st == 'CONNECTED' || st == 'ACTIVE') {
      return {
        'success': true,
        'startedAt': statusRes['startedAt'],
        'endsAt': statusRes['endsAt'],
        'serverNow': statusRes['serverNow'],
        'remainingSeconds': statusRes['remainingSeconds'],
        if (statusRes['agoraAppId'] != null) 'agoraAppId': statusRes['agoraAppId'],
        if (statusRes['agoraChannel'] != null) 'agoraChannel': statusRes['agoraChannel'],
        if (statusRes['agoraToken'] != null) 'agoraToken': statusRes['agoraToken'],
      };
    }
    return null;
  }

  Map<String, dynamic> _buildAcceptedCallPayload({
    required String callId,
    required CallKitParams callKitParams,
    required Map<String, dynamic> res,
  }) {
    final extra = callKitParams.extra ?? {};
    final callerName = extra['callerName']?.toString() ?? callKitParams.nameCaller ?? 'LinkUp Member';
    final callerAvatar = CreatorModel.sanitizeImageUrl(
      extra['callerPhoto']?.toString() ?? extra['callerAvatar']?.toString() ?? callKitParams.avatar ?? '',
    );
    final ratePerMin = int.tryParse('${extra['ratePerMin'] ?? 50}') ?? 50;
    final isVideo = (extra['callType']?.toString() ?? 'VIDEO') == 'VIDEO';

    final remoteCreator = CreatorModel(
      id: extra['callerId']?.toString() ?? 'caller',
      name: callerName,
      age: int.tryParse('${extra['callerAge'] ?? 22}') ?? 22,
      photoUrl: callerAvatar,
      diamondsPerMin: ratePerMin,
    );

    return {
      'creator': remoteCreator,
      'isVideo': isVideo,
      'callId': callId,
      'remainingSeconds': (res['remainingSeconds'] as num?)?.toInt(),
      'startedAt': res['startedAt'] != null ? DateTime.tryParse(res['startedAt'].toString()) : null,
      'endsAt': res['endsAt'] != null ? DateTime.tryParse(res['endsAt'].toString()) : null,
      'serverNow': res['serverNow'] != null ? DateTime.tryParse(res['serverNow'].toString()) : null,
      'agoraAppId': res['agoraAppId']?.toString(),
      'agoraChannel': res['agoraChannel']?.toString(),
      'agoraToken': res['agoraToken']?.toString(),
    };
  }

  Future<void> checkActiveCallkitOnColdStart() async {
    if (kIsWeb) return;
    try {
      final calls = await FlutterCallkitIncoming.activeCalls();
      if (calls.isEmpty) return;

      for (final call in calls) {
        if (!call.isAccepted) continue;
        final callId = call.id;
        if (callId.isEmpty) continue;
        if (_pendingAcceptedCall?['callId']?.toString() == callId) return;

        await FlutterCallkitIncoming.endCall(callId).catchError((_) {});
        AppState.instance.dismissIncomingCall(callId: callId);

        await _restoreAuthFromStorage();
        final res = await _acceptOrGetActiveCall(callId);
        if (res == null) continue;

        _pendingAcceptedCall = _buildAcceptedCallPayload(
          callId: callId,
          callKitParams: call,
          res: res,
        );
        return;
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[CallNotificationService] Cold start CallKit check error: $e');
      }
    }
  }

  Future<void> _handleCallkitEvent(CallEvent event) async {
    switch (event) {
      case CallEventActionCallAccept(:final callKitParams):
        final callId = callKitParams.id;
        await FlutterCallkitIncoming.endCall(callId);
        AppState.instance.dismissIncomingCall(callId: callId);

        await _restoreAuthFromStorage();

        if (!isSplashCompleted) {
          try {
            await ApiService.instance.probeBackendUrl().timeout(const Duration(seconds: 3));
          } catch (_) {}
        }

        final res = await _acceptOrGetActiveCall(callId);
        if (res == null) return;

        final payload = _buildAcceptedCallPayload(
          callId: callId,
          callKitParams: callKitParams,
          res: res,
        );

        final navState = rootNavigatorKey.currentState;
        if (isSplashCompleted && navState != null) {
          navState.push(
            MaterialPageRoute(
              builder: (_) => ActiveCallScreen(
                creator: payload['creator'] as CreatorModel,
                isVideoCall: payload['isVideo'] == true,
                callId: callId,
                isCaller: false,
                initialDurationSeconds: payload['remainingSeconds'] as int?,
                startedAt: payload['startedAt'] as DateTime?,
                endsAt: payload['endsAt'] as DateTime?,
                serverNow: payload['serverNow'] as DateTime?,
                agoraAppId: payload['agoraAppId']?.toString(),
                agoraChannel: payload['agoraChannel']?.toString(),
                agoraToken: payload['agoraToken']?.toString(),
              ),
            ),
          );
        } else {
          _pendingAcceptedCall = payload;
        }
        break;

      case CallEventActionCallDecline(:final callKitParams):
        final callId = callKitParams.id;
        await FlutterCallkitIncoming.endCall(callId);
        AppState.instance.dismissIncomingCall(callId: callId);
        await ApiService.instance.rejectCall(callId, reason: 'USER_DECLINED');
        break;

      case CallEventActionCallTimeout(:final id):
        await FlutterCallkitIncoming.endCall(id);
        AppState.instance.dismissIncomingCall(callId: id);
        await ApiService.instance.rejectCall(id, reason: 'NO_ANSWER');
        break;

      case CallEventActionCallEnded(:final callKitParams):
        AppState.instance.dismissIncomingCall(callId: callKitParams.id);
        break;

      default:
        break;
    }
  }

  void dispose() {
    _callkitSub?.cancel();
    _tokenRefreshSub?.cancel();
  }
}
