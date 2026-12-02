import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_callkit_incoming/entities/entities.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';
import 'package:version1/firebase_options.dart';
import 'package:version1/models/creator_model.dart';
import 'package:version1/screens/active_call_screen.dart';
import 'package:version1/services/api_service.dart';
import 'package:version1/services/app_state.dart';
import 'package:version1/services/navigation_service.dart';

/// Top-level background FCM handler for WhatsApp/Instagram-style incoming call ringing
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
    debugPrint('[FCM Background] Firebase init error: $e');
  }

  final data = message.data;
  final type = data['type']?.toString() ?? '';
  if (type == 'INCOMING_CALL' || type == 'CREATOR_CALL_INVITE') {
    await CallNotificationService.showNativeIncomingCall(data);
  }
}

class CallNotificationService {
  CallNotificationService._();
  static final CallNotificationService instance = CallNotificationService._();

  bool _initialized = false;
  StreamSubscription<CallEvent?>? _callkitSub;
  StreamSubscription<String>? _tokenRefreshSub;

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;

    if (kIsWeb) {
      // Web relies on foreground polling / Socket.IO; CallKit is mobile-only.
      return;
    }

    try {
      final messaging = FirebaseMessaging.instance;
      await messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
        criticalAlert: true,
      );

      // Foreground FCM messages -> show in-app IncomingCallOverlay immediately
      FirebaseMessaging.onMessage.listen((RemoteMessage message) {
        final data = message.data;
        final type = data['type']?.toString() ?? '';
        if (type == 'INCOMING_CALL' || type == 'CREATOR_CALL_INVITE') {
          _deliverToInAppOverlay(data);
        }
      });

      // Handle token refresh automatically
      _tokenRefreshSub = messaging.onTokenRefresh.listen((newToken) {
        final uid = AppState.instance.backendUserId;
        if (uid != null && uid.isNotEmpty && newToken.isNotEmpty) {
          ApiService.instance.updateFcmToken(userId: uid, fcmToken: newToken);
        }
      });

      // Listen to CallKit Accept / Decline / Timeout actions from native OS screen
      _callkitSub = FlutterCallkitIncoming.onEvent.listen((CallEvent? event) {
        if (event == null) return;
        _handleCallkitEvent(event);
      });
    } catch (e) {
      debugPrint('[CallNotificationService] Init error: $e');
    }
  }

  Future<void> registerTokenForUser(String userId) async {
    if (kIsWeb || userId.isEmpty) return;
    try {
      final token = await FirebaseMessaging.instance.getToken();
      if (token != null && token.isNotEmpty) {
        await ApiService.instance.updateFcmToken(
          userId: userId,
          fcmToken: token,
        );
      }
    } catch (e) {
      debugPrint('[CallNotificationService] Token sync error: $e');
    }
  }

  static Future<void> showNativeIncomingCall(Map<String, dynamic> data) async {
    if (kIsWeb) return;
    final callId = data['callId']?.toString() ?? 'call_${DateTime.now().millisecondsSinceEpoch}';
    final callerName = data['callerName']?.toString() ?? 'LinkUp Member';
    final callerAvatar = CreatorModel.sanitizeImageUrl(data['callerAvatar']?.toString() ?? '');
    final callType = data['callType']?.toString() ?? 'VIDEO';
    final isCreatorInvite = data['type']?.toString() == 'CREATOR_CALL_INVITE';

    final params = CallKitParams(
      id: callId,
      nameCaller: callerName,
      appName: 'LinkUp',
      avatar: callerAvatar.isNotEmpty ? callerAvatar : null,
      handle: isCreatorInvite ? 'Invited you to a 1-on-1 Video Call' : 'Incoming Video Call',
      type: callType == 'VOICE' ? 0 : 1,
      duration: 30000,
      extra: Map<String, dynamic>.from(data),
      missedCallNotification: const NotificationParams(
        showNotification: true,
        isShowCallback: false,
        subtitle: 'Missed Video Call',
      ),
      android: const AndroidParams(
        isCustomNotification: true,
        isShowLogo: false,
        ringtonePath: 'ringtone_default',
        backgroundColor: '#0F2B32',
        actionColor: '#007A78',
        textColor: '#FFFFFF',
        incomingCallNotificationChannelName: 'LinkUp Incoming Calls',
        missedCallNotificationChannelName: 'LinkUp Missed Calls',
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
      debugPrint('[CallNotificationService] showCallkitIncoming error: $e');
    }
  }

  void _deliverToInAppOverlay(Map<String, dynamic> data) {
    final callId = data['callId']?.toString() ?? '';
    if (callId.isEmpty) return;

    AppState.instance.setIncomingCall({
      'callId': callId,
      'callType': data['callType']?.toString() ?? 'VIDEO',
      'ratePerMin': int.tryParse('${data['ratePerMin'] ?? 500}') ?? 500,
      'agoraChannel': data['agoraChannel']?.toString() ?? '',
      'isCreatorInvite': data['type']?.toString() == 'CREATOR_CALL_INVITE',
      'caller': {
        'id': data['callerId']?.toString() ?? 'caller',
        'name': data['callerName']?.toString() ?? 'LinkUp Member',
        'photoUrl': CreatorModel.sanitizeImageUrl(data['callerAvatar']?.toString() ?? ''),
      },
    });
  }

  Future<void> _handleCallkitEvent(CallEvent event) async {
    switch (event) {
      case CallEventActionCallAccept(:final callKitParams):
        final callId = callKitParams.id;
        final extra = callKitParams.extra ?? {};
        await FlutterCallkitIncoming.endCall(callId);
        AppState.instance.dismissIncomingCall(callId: callId);

        final res = await ApiService.instance.acceptCall(callId);
        if (res['success'] != true) return;

        final startedAt = res['startedAt'] != null ? DateTime.tryParse(res['startedAt'].toString()) : null;
        final endsAt = res['endsAt'] != null ? DateTime.tryParse(res['endsAt'].toString()) : null;
        final serverNow = res['serverNow'] != null ? DateTime.tryParse(res['serverNow'].toString()) : null;
        final remainingSeconds = (res['remainingSeconds'] as num?)?.toInt();

        final callerName = extra['callerName']?.toString() ?? callKitParams.nameCaller ?? 'LinkUp Member';
        final callerAvatar = CreatorModel.sanitizeImageUrl(extra['callerAvatar']?.toString() ?? callKitParams.avatar ?? '');
        final ratePerMin = int.tryParse('${extra['ratePerMin'] ?? 50}') ?? 50;
        final isVideo = (extra['callType']?.toString() ?? 'VIDEO') == 'VIDEO';

        final remoteCreator = CreatorModel(
          id: extra['callerId']?.toString() ?? 'caller',
          name: callerName,
          age: 24,
          photoUrl: callerAvatar,
          diamondsPerMin: ratePerMin,
        );

        final navState = rootNavigatorKey.currentState;
        if (navState != null) {
          navState.push(
            MaterialPageRoute(
              builder: (_) => ActiveCallScreen(
                creator: remoteCreator,
                isVideoCall: isVideo,
                callId: callId,
                isCaller: false,
                initialDurationSeconds: remainingSeconds,
                startedAt: startedAt,
                endsAt: endsAt,
                serverNow: serverNow,
              ),
            ),
          );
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
        await ApiService.instance.rejectCall(id, reason: 'CALL_TIMEOUT');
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
