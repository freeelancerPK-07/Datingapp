import 'dart:async';
import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;
import 'package:version1/models/admin_settings_model.dart';
import 'package:version1/models/call_record_model.dart';
import 'package:version1/models/creator_model.dart';
import 'package:version1/models/notification_models.dart';
import 'package:version1/models/user_profile_model.dart';
import 'package:version1/models/wallet_model.dart';
import 'package:version1/screens/welcome_screen.dart';
import 'package:version1/services/api_service.dart';
import 'package:version1/services/call_notification_service.dart';
import 'package:version1/services/navigation_service.dart';

class CallCheckResult {
  final bool isAllowed;
  final String? errorMessage;
  final bool isInsufficientBalance;

  const CallCheckResult({
    required this.isAllowed,
    this.errorMessage,
    this.isInsufficientBalance = false,
  });
}

class AppState extends ChangeNotifier {
  static final AppState instance = AppState._internal();
  factory AppState() => instance;
  AppState._internal() {
    loadAppConfig();
    _loadCachedCreators();
    syncCreatorsFromBackend();
  }

  Future<void> _loadCachedCreators() async {
    try {
      final raw = await _storage.read(key: 'creators_cache_v1');
      if (raw != null && raw.isNotEmpty && _allCreators.isEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          final cached = decoded
              .whereType<Map>()
              .map((e) => CreatorModel.fromJson(Map<String, dynamic>.from(e)))
              .toList();
          if (cached.isNotEmpty && _allCreators.isEmpty) {
            _allCreators.addAll(cached);
            notifyListeners();
          }
        }
      }
    } catch (_) {}
  }

  static const FlutterSecureStorage _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(
      resetOnError: true,
    ),
  );

  String? _backendUserId;
  String? get backendUserId => _backendUserId;

  // Socket.IO & Call Event Streams
  io.Socket? _socket;
  final StreamController<Map<String, dynamic>> _callEndedController =
      StreamController<Map<String, dynamic>>.broadcast();
  final StreamController<Map<String, dynamic>> _callAcceptedController =
      StreamController<Map<String, dynamic>>.broadcast();
  final StreamController<Map<String, dynamic>> _callLowBalanceController =
      StreamController<Map<String, dynamic>>.broadcast();
  final StreamController<Map<String, dynamic>> _callRequestController =
      StreamController<Map<String, dynamic>>.broadcast();
  final StreamController<Map<String, dynamic>> _notificationEventController =
      StreamController<Map<String, dynamic>>.broadcast();
  final StreamController<Map<String, dynamic>> _walletUpdateController =
      StreamController<Map<String, dynamic>>.broadcast();

  Stream<Map<String, dynamic>> get onCallEnded => _callEndedController.stream;
  Stream<Map<String, dynamic>> get callEndedStream => _callEndedController.stream;
  Stream<Map<String, dynamic>> get onCallAccepted => _callAcceptedController.stream;
  Stream<Map<String, dynamic>> get onCallLowBalance => _callLowBalanceController.stream;
  Stream<Map<String, dynamic>> get onCallRequest => _callRequestController.stream;
  Stream<Map<String, dynamic>> get callRequestEventStream => _callRequestController.stream;
  Stream<Map<String, dynamic>> get notificationEventStream => _notificationEventController.stream;
  Stream<Map<String, dynamic>> get walletUpdateStream => _walletUpdateController.stream;

  Timer? _txSyncDebounceTimer;
  String? _socketToken;

  void _connectSocket(String userId) {
    if (userId.isEmpty) return;
    final token = ApiService.instance.authToken;
    if (_socket != null && _socket!.connected && _socketToken == token) {
      _socket!.emit('user:join', userId);
      _stopIncomingCallPollTimer();
      return;
    }
    _socket?.dispose();
    _socketToken = token;
    final baseOrigin = ApiService.instance.baseUrl.replaceAll('/api/v1', '');
    final builder = io.OptionBuilder()
        .setTransports(['websocket', 'polling'])
        .enableAutoConnect();
    if (token != null && token.isNotEmpty) {
      builder.setAuth({'token': token});
    }
    _socket = io.io(baseOrigin, builder.build());
    _socket!.onConnect((_) {
      _socket?.emit('user:join', userId);
      _stopIncomingCallPollTimer();
    });
    _socket!.onReconnect((_) {
      _socket?.emit('user:join', userId);
      _stopIncomingCallPollTimer();
    });
    _socket!.onDisconnect((_) {
      _ensureSmartIncomingCallPolling();
    });
    _socket!.onConnectError((_) {
      _ensureSmartIncomingCallPolling();
    });
    _socket!.on('call:incoming', (data) => _handleSocketEvent('call:incoming', data));
    _socket!.on('call:invite', (data) => _handleSocketEvent('call:invite', data));
    _socket!.on('creator:status_change', (data) => _handleSocketEvent('creator:status_change', data));
    _socket!.on('call:request', (data) => _handleSocketEvent('call:request', data));
    _socket!.on('call_request:new', (data) => _handleSocketEvent('call_request:new', data));
    _socket!.on('call_request:updated', (data) => _handleSocketEvent('call_request:updated', data));
    _socket!.on('notification:new', (data) => _handleSocketEvent('notification:new', data));
    _socket!.on('creators:refresh', (data) => _handleSocketEvent('creators:refresh', data));
    _socket!.on('creator:status', (data) => _handleSocketEvent('creator:status', data));
    _socket!.on('account:suspended', (data) => _handleSocketEvent('account:suspended', data));
    _socket!.on('creator:interaction', (data) => _handleSocketEvent('creator:interaction', data));
    _socket!.on('config:updated', (data) => _handleSocketEvent('config:updated', data));
    _socket!.on('wallet:update', (data) => _handleSocketEvent('wallet:update', data));
    _socket!.on('call:ended', (data) => _handleSocketEvent('call:ended', data));
    _socket!.on('call:accepted', (data) => _handleSocketEvent('call:accepted', data));
    _socket!.on('call:low_balance', (data) => _handleSocketEvent('call:low_balance', data));
    _socket!.connect();
  }

  @visibleForTesting
  void handleSocketEventForTest(String event, dynamic data) {
    _handleSocketEvent(event, data);
  }

  void _handleSocketEvent(String event, dynamic data) {
    switch (event) {
      case 'call:incoming':
      case 'call:invite':
        _handleIncomingSocketCall(data);
        break;
      case 'creator:status_change':
        _onCreatorStatusChange(data);
        break;
      case 'call:request':
      case 'call_request:new':
        refreshUnreadNotifications();
        if (data is Map) {
          final map = Map<String, dynamic>.from(data);
          map.putIfAbsent('event', () => 'new');
          _callRequestController.add(map);
        } else {
          _callRequestController.add({'event': 'new'});
        }
        notifyListeners();
        break;
      case 'call_request:updated':
        if (data is Map) {
          final map = Map<String, dynamic>.from(data);
          map.putIfAbsent('event', () => 'updated');
          _callRequestController.add(map);
          final status = (map['status']?.toString() ?? '').toUpperCase();
          final callId = map['callId']?.toString() ?? '';
          if (status == 'ACCEPTED' &&
              callId.isNotEmpty &&
              _incomingCall == null &&
              !_handledCallIds.contains(callId)) {
            Future.delayed(const Duration(milliseconds: 600), () {
              if (_incomingCall == null && !_handledCallIds.contains(callId)) {
                syncIncomingCallOnce();
              }
            });
          }
        } else {
          _callRequestController.add({'event': 'updated'});
        }
        notifyListeners();
        break;
      case 'notification:new':
        _onNotificationNew(data);
        break;
      case 'creators:refresh':
        syncCreatorsFromBackend(silent: true);
        break;
      case 'creator:status':
        if (data is Map && data['isCreator'] != null) {
          setCreatorStatus(data['isCreator'] == true);
        }
        syncCreatorsFromBackend(silent: true);
        break;
      case 'account:suspended':
        logout().then((_) {
          rootNavigatorKey.currentState?.pushAndRemoveUntil(
            MaterialPageRoute(builder: (_) => const WelcomeScreen()),
            (_) => false,
          );
        });
        break;
      case 'creator:interaction':
        if (data is Map) {
          final map = Map<String, dynamic>.from(data);
          final cid = map['creatorId']?.toString() ?? '';
          if (cid.isNotEmpty) {
            final likes = (map['likesCount'] as num?)?.toInt();
            final followers = (map['followersCount'] as num?)?.toInt() ??
                int.tryParse(map['followers']?.toString() ?? '');
            if (likes != null) _creatorLikeCounts[cid] = likes;
            if (followers != null) _creatorFollowerCounts[cid] = followers;
            notifyListeners();
          }
        }
        break;
      case 'config:updated':
        if (data is Map && data['settings'] is Map) {
          _mergeAppConfigSettings(Map<String, dynamic>.from(data['settings'] as Map));
          notifyListeners();
        }
        syncConfigFromBackend();
        syncCreatorsFromBackend(silent: true);
        break;
      case 'wallet:update':
        _onWalletUpdate(data);
        break;
      case 'call:ended':
        if (data is Map) {
          final map = Map<String, dynamic>.from(data);
          final callId = map['callId']?.toString();
          if (callId != null && callId.isNotEmpty) {
            dismissIncomingCall(callId: callId);
          }
          _callEndedController.add(map);
        }
        if (_backendUserId != null && _backendUserId!.isNotEmpty) {
          fetchCallHistory();
        }
        break;
      case 'call:accepted':
        if (data is Map) {
          _callAcceptedController.add(Map<String, dynamic>.from(data));
        }
        break;
      case 'call:low_balance':
        if (data is Map) {
          _callLowBalanceController.add(Map<String, dynamic>.from(data));
        }
        break;
      default:
        break;
    }
  }

  void _handleIncomingSocketCall(dynamic data) {
    if (data is! Map) return;
    final map = Map<String, dynamic>.from(data);
    final callId = map['callId']?.toString() ?? '';
    if (callId.isEmpty) return;

    final nestedCaller = map['caller'] is Map
        ? Map<String, dynamic>.from(map['caller'] as Map)
        : <String, dynamic>{};
    final callerId = nestedCaller['id']?.toString() ??
        map['callerId']?.toString() ??
        'caller';
    final callerName = nestedCaller['name']?.toString() ??
        map['callerName']?.toString() ??
        'LinkUp Member';
    final callerAge = int.tryParse(
          '${nestedCaller['age'] ?? map['callerAge'] ?? 22}',
        ) ??
        22;
    final rawPhoto = nestedCaller['avatarUrl']?.toString() ??
        nestedCaller['photoUrl']?.toString() ??
        map['callerAvatar']?.toString() ??
        map['callerPhoto']?.toString() ??
        '';
    final ratePerMin = int.tryParse(
          '${map['effectiveRate'] ?? map['ratePerMin'] ?? 50}',
        ) ??
        50;

    setIncomingCall({
      'callId': callId,
      'callType': map['callType']?.toString() ?? 'VIDEO',
      'ratePerMin': ratePerMin,
      'rateLabel': '$ratePerMin Coins/min',
      'readyToCall': true,
      'vibrate': true,
      'agoraChannel': map['agoraChannel']?.toString() ?? '',
      if (map['agoraAppId'] != null) 'agoraAppId': map['agoraAppId'],
      if (map['agoraToken'] != null) 'agoraToken': map['agoraToken'],
      if (map['endsAt'] != null) 'endsAt': map['endsAt'],
      if (map['durationMinutes'] != null) 'durationMinutes': map['durationMinutes'],
      'isCreatorInvite': map['isCreatorInvite'] == true,
      'caller': {
        'id': callerId,
        'name': callerName,
        'age': callerAge,
        'photoUrl': CreatorModel.sanitizeImageUrl(rawPhoto),
      },
    });
  }

  void _onCreatorStatusChange(dynamic data) {
    if (data is! Map) return;
    final map = Map<String, dynamic>.from(data);
    final creatorId = map['creatorId']?.toString() ?? '';
    if (creatorId.isEmpty) return;
    bool changed = false;
    for (int i = 0; i < _allCreators.length; i++) {
      final cur = _allCreators[i];
      if (cur.id == creatorId || cur.userId == creatorId) {
        final nextOnline = map['isOnline'] is bool ? map['isOnline'] as bool : cur.isOnline;
        final nextBusy = map['isBusy'] is bool
            ? map['isBusy'] as bool
            : (map['isAvailable'] is bool
                ? (nextOnline && !(map['isAvailable'] as bool))
                : (!nextOnline ? false : cur.isBusy));
        _allCreators[i] = cur.copyWith(
          isOnline: nextOnline,
          isBusy: nextBusy,
          statusText: !nextOnline ? 'Offline' : (nextBusy ? 'Busy' : 'Online'),
        );
        changed = true;
      }
    }
    if (changed) {
      notifyListeners();
    }
  }

  void _onNotificationNew(dynamic data) {
    if (data is Map) {
      final map = Map<String, dynamic>.from(data);
      final countFromServer = (map['unreadCount'] as num?)?.toInt();
      if (countFromServer != null) {
        _unreadNotificationCount = countFromServer;
      } else {
        _unreadNotificationCount += 1;
      }
      _notificationEventController.add(map);
      notifyListeners();
    }
  }

  void _onWalletUpdate(dynamic data) {
    if (data is! Map) return;
    final map = Map<String, dynamic>.from(data);
    final bal = (map['balance'] as num?)?.toInt();
    final isCreatorEarnings = map['isCreatorEarnings'] == true;
    if (bal != null) {
      if (!isCreatorEarnings) {
        _availableCoins = bal;
      } else {
        _creatorEarnings = bal.toDouble();
        if (isCreator) {
          _availableCoins = bal;
        }
      }
    }
    _walletUpdateController.add(map);
    notifyListeners();
    if (_backendUserId != null && _backendUserId!.isNotEmpty) {
      _txSyncDebounceTimer?.cancel();
      _txSyncDebounceTimer = Timer(const Duration(milliseconds: 350), () {
        syncTransactionsFromBackend();
      });
    }
  }

  void joinCallRoom(String callId) {
    if (callId.isEmpty) return;
    _socket?.emit('call:join', callId);
  }

  // Server Economy Config & Coin Packs (cached locally)
  List<Map<String, dynamic>> _coinPacks = [];
  Map<String, dynamic> _appConfig = {
    'creatorSharePercent': 70,
    'commissionPercent': 30,
    'withdrawRateInrPerCoin': 1.0,
    'minWithdrawInr': 500,
    'minCallRate': 10,
    'maxCallRate': 100,
    'minBalanceMinutes': 2,
    'maxCallDurationMinutes': 60,
    'inviteExpirySeconds': 120,
    'creatorFeeMonthlyInr': 299,
    'creatorFeeYearlyInr': 2499,
    'boostDurationMinutes': 30,
    'boostCooldownHours': 6,
    'boostMaxPerDay': 3,
    'boostCostCoins': 0,
    'happyHourDiscountPercent': 20,
    'happyHourDurationMinutes': 60,
    'happyHourMaxPerDay': 2,
    'isVideoConnectionEnabled': true,
    'isFreezeBalance': false,
  };

  List<Map<String, dynamic>> get coinPacks => List.unmodifiable(_coinPacks);
  Map<String, dynamic> get appConfig => Map.unmodifiable(_appConfig);
  double get withdrawRateInrPerCoin => (_appConfig['withdrawRateInrPerCoin'] as num?)?.toDouble() ?? 1.0;
  int get minWithdrawInr => (_appConfig['minWithdrawInr'] as num?)?.toInt() ?? 500;
  int get minCallRate => (_appConfig['minCallRate'] as num?)?.toInt() ?? 10;
  int get maxCallRate => (_appConfig['maxCallRate'] as num?)?.toInt() ?? 100;
  int get minBalanceMinutes => (_appConfig['minBalanceMinutes'] as num?)?.toInt() ?? 2;
  int get maxCallDurationMinutes => (_appConfig['maxCallDurationMinutes'] as num?)?.toInt() ?? 60;
  int get inviteExpirySeconds => (_appConfig['inviteExpirySeconds'] as num?)?.toInt() ?? 120;
  int get creatorFeeMonthlyInr => (_appConfig['creatorFeeMonthlyInr'] as num?)?.toInt() ?? 299;
  int get creatorFeeYearlyInr => (_appConfig['creatorFeeYearlyInr'] as num?)?.toInt() ?? 2499;
  int get boostDurationMinutes => (_appConfig['boostDurationMinutes'] as num?)?.toInt() ?? 30;
  int get boostCostCoins => (_appConfig['boostCostCoins'] as num?)?.toInt() ?? 0;
  int get happyHourDiscountPercent => (_appConfig['happyHourDiscountPercent'] as num?)?.toInt() ?? 20;
  int get happyHourDurationMinutes => (_appConfig['happyHourDurationMinutes'] as num?)?.toInt() ?? 60;
  bool get isVideoConnectionEnabled =>
      _appConfig['isVideoConnectionEnabled'] != false && _adminSettings.isVideoConnectionEnabled;
  bool get isFreezeBalance =>
      _appConfig['isFreezeBalance'] == true || _adminSettings.isFreezeBalance;

  void _mergeAppConfigSettings(Map<String, dynamic> settings) {
    _appConfig = {
      ..._appConfig,
      ...settings,
    };
    _adminSettings = _adminSettings.copyWith(
      isVideoConnectionEnabled: _appConfig['isVideoConnectionEnabled'] != false,
      isFreezeBalance: _appConfig['isFreezeBalance'] == true,
      paymentUpiId: _appConfig['paymentUpiId']?.toString(),
    );
  }

  Future<void> syncConfigFromBackend() => loadAppConfig();

  Future<void> loadAppConfig() async {
    try {
      final cached = await _storage.read(key: 'app_config_cache');
      if (cached != null && cached.isNotEmpty) {
        final decoded = jsonDecode(cached);
        if (decoded is Map) {
          if (decoded['packs'] is List) {
            _coinPacks = (decoded['packs'] as List)
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList();
          }
          if (decoded['settings'] is Map) {
            _mergeAppConfigSettings(Map<String, dynamic>.from(decoded['settings'] as Map));
          }
          notifyListeners();
        }
      }
    } catch (_) {}

    try {
      final res = await ApiService.instance.fetchAppConfig();
      if (res['success'] == true) {
        if (res['packs'] is List) {
          _coinPacks = (res['packs'] as List)
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
        }
        if (res['settings'] is Map) {
          _mergeAppConfigSettings(Map<String, dynamic>.from(res['settings'] as Map));
        }
        await _storage.write(
          key: 'app_config_cache',
          value: jsonEncode({'packs': _coinPacks, 'settings': _appConfig}),
        );
        notifyListeners();
      }
    } catch (_) {}
  }

  // Real-time Incoming Call State
  Map<String, dynamic>? _incomingCall;
  Map<String, dynamic>? get incomingCall => _incomingCall;
  final Set<String> _handledCallIds = {};
  Timer? _incomingCallPollTimer;
  bool _isAppForeground = true;

  void _stopIncomingCallPollTimer() {
    _incomingCallPollTimer?.cancel();
    _incomingCallPollTimer = null;
  }

  void setAppForeground(bool isForeground) {
    if (_isAppForeground == isForeground) return;
    _isAppForeground = isForeground;
    if (!isForeground) {
      _stopIncomingCallPollTimer();
    } else {
      _ensureSmartIncomingCallPolling();
      if (_socket?.connected != true) {
        syncIncomingCallOnce();
      }
    }
  }

  Future<void> syncIncomingCallOnce() async {
    final activeUid = _backendUserId;
    final activeToken = ApiService.instance.authToken;
    if (activeUid == null ||
        activeUid.isEmpty ||
        activeToken == null ||
        activeToken.isEmpty) {
      return;
    }
    try {
      final res = await ApiService.instance.checkIncomingCall(userId: activeUid);
      if (res['success'] == true) {
        final inc = res['incomingCall'];
        if (inc != null) {
          final incId = inc['callId']?.toString() ?? '';
          if (incId.isNotEmpty && _handledCallIds.contains(incId)) {
            return;
          }
          if (_incomingCall == null || _incomingCall!['callId'] != incId) {
            _incomingCall = Map<String, dynamic>.from(inc);
            notifyListeners();
          }
        } else if (_incomingCall != null) {
          _incomingCall = null;
          notifyListeners();
        }
      }
    } catch (_) {}
  }

  void _ensureSmartIncomingCallPolling() {
    final uid = _backendUserId;
    final token = ApiService.instance.authToken;
    if (!_isAppForeground ||
        uid == null ||
        uid.isEmpty ||
        token == null ||
        token.isEmpty ||
        (_socket?.connected == true)) {
      _stopIncomingCallPollTimer();
      return;
    }
    if (_incomingCallPollTimer != null && _incomingCallPollTimer!.isActive) {
      return;
    }
    _incomingCallPollTimer = Timer.periodic(const Duration(seconds: 15), (_) async {
      final activeUid = _backendUserId;
      final activeToken = ApiService.instance.authToken;
      if (!_isAppForeground ||
          activeUid == null ||
          activeUid.isEmpty ||
          activeToken == null ||
          activeToken.isEmpty ||
          (_socket?.connected == true)) {
        _stopIncomingCallPollTimer();
        return;
      }
      await syncIncomingCallOnce();
    });
  }

  void startIncomingCallListener() {
    _ensureSmartIncomingCallPolling();
  }

  void setIncomingCall(Map<String, dynamic> call) {
    final callId = call['callId']?.toString() ?? '';
    if (callId.isNotEmpty && _handledCallIds.contains(callId)) return;
    _incomingCall = Map<String, dynamic>.from(call);
    notifyListeners();
  }

  void dismissIncomingCall({String? callId}) {
    final id = callId ?? _incomingCall?['callId']?.toString();
    if (id != null && id.isNotEmpty) {
      _handledCallIds.add(id);
    }
    _incomingCall = null;
    notifyListeners();
  }

  Future<Map<String, dynamic>> initiateCallToCreator({
    required String creatorId,
    String callType = 'VIDEO',
  }) async {
    final uid = _backendUserId;
    if (uid == null || uid.isEmpty) {
      return {'success': false, 'error': 'Please login first'};
    }
    return await ApiService.instance.initiateCall(
      callerId: uid,
      creatorId: creatorId,
      callType: callType,
    );
  }

  void setBackendUserId(String id) {
    _backendUserId = id;
    ApiService.instance.setCurrentUserId(id);
    _hydratePersistedUserState(id);
    _connectSocket(id);
    syncWalletFromBackend();
    fetchCallHistory();
    _ensureSmartIncomingCallPolling();
    CallNotificationService.instance.registerTokenForUser(id);
    loadNotificationPrefs();
    refreshUnreadNotifications();
  }

  Future<void> _hydratePersistedUserState(String userId) async {
    if (userId.isEmpty) return;
    try {
      final results = await Future.wait([
        _storage.read(key: 'liked_creator_ids_$userId'),
        _storage.read(key: 'followed_creator_ids_$userId'),
        _storage.read(key: 'saved_creator_ids_$userId'),
        _storage.read(key: 'is_creator_$userId'),
        _storage.read(key: 'user_profile_json_$userId'),
      ]);
      bool changed = false;
      final likedRaw = results[0];
      if (likedRaw != null && likedRaw.isNotEmpty) {
        final decoded = jsonDecode(likedRaw);
        if (decoded is List) {
          _likedCreatorIds.addAll(decoded.map((e) => e.toString()).where((e) => e.isNotEmpty));
          changed = true;
        }
      }
      final followedRaw = results[1];
      if (followedRaw != null && followedRaw.isNotEmpty) {
        final decoded = jsonDecode(followedRaw);
        if (decoded is List) {
          _followedCreatorIds.addAll(decoded.map((e) => e.toString()).where((e) => e.isNotEmpty));
          changed = true;
        }
      }
      final savedRaw = results[2];
      if (savedRaw != null && savedRaw.isNotEmpty) {
        final decoded = jsonDecode(savedRaw);
        if (decoded is List) {
          _savedCreatorIds.addAll(decoded.map((e) => e.toString()).where((e) => e.isNotEmpty));
          changed = true;
        }
      }
      if (results[3] == 'true' && !_isCreator) {
        _isCreator = true;
        changed = true;
      }
      final profileRaw = results[4];
      if (profileRaw != null && profileRaw.isNotEmpty) {
        try {
          final restored = UserProfile.fromJson(profileRaw);
          if (restored.name.isNotEmpty ||
              restored.photoUrl.isNotEmpty ||
              restored.galleryPhotos.isNotEmpty ||
              restored.bio.isNotEmpty) {
            _userProfile = restored;
            if (restored.name.isNotEmpty) _userName = restored.name;
            if (restored.city.isNotEmpty) _userCity = restored.city;
            if (restored.bio.isNotEmpty) _userBio = restored.bio;
            changed = true;
          }
        } catch (_) {}
      }
      if (changed) notifyListeners();
    } catch (_) {}
  }

  Future<void> _persistUserProfile() async {
    final uid = _backendUserId;
    if (uid == null || uid.isEmpty) return;
    try {
      await _storage.write(
        key: 'user_profile_json_$uid',
        value: _userProfile.toJson(),
      );
    } catch (_) {}
  }

  Future<void> _persistInteractions() async {
    final uid = _backendUserId;
    if (uid == null || uid.isEmpty) return;
    try {
      await Future.wait([
        _storage.write(key: 'liked_creator_ids_$uid', value: jsonEncode(_likedCreatorIds.toList())),
        _storage.write(key: 'followed_creator_ids_$uid', value: jsonEncode(_followedCreatorIds.toList())),
        _storage.write(key: 'saved_creator_ids_$uid', value: jsonEncode(_savedCreatorIds.toList())),
      ]);
    } catch (_) {}
  }

  // Notification Prefs & Unread Count
  NotificationPrefs _notificationPrefs = const NotificationPrefs();
  NotificationPrefs get notificationPrefs => _notificationPrefs;

  int _unreadNotificationCount = 0;
  int get unreadNotificationCount => _unreadNotificationCount;

  bool _batteryCardDismissed = false;
  bool get batteryCardDismissed => _batteryCardDismissed;

  Future<void> loadNotificationPrefs() async {
    if (_backendUserId == null) return;
    try {
      final dismissed = await _storage.read(key: 'battery_card_dismissed');
      _batteryCardDismissed = dismissed == 'true';
    } catch (_) {}
    final res = await ApiService.instance.fetchNotificationPrefs();
    if (res['success'] == true && res['prefs'] is Map) {
      _notificationPrefs = NotificationPrefs.fromJson(
        Map<String, dynamic>.from(res['prefs'] as Map),
      );
      notifyListeners();
    }
  }

  Future<bool> updateNotificationPrefs(NotificationPrefs next) async {
    final prev = _notificationPrefs;
    _notificationPrefs = next;
    notifyListeners();
    final res = await ApiService.instance.updateNotificationPrefs(next.toJson());
    if (res['success'] == true && res['prefs'] is Map) {
      _notificationPrefs = NotificationPrefs.fromJson(
        Map<String, dynamic>.from(res['prefs'] as Map),
      );
      notifyListeners();
      return true;
    }
    _notificationPrefs = prev;
    notifyListeners();
    return false;
  }

  Future<void> refreshUnreadNotifications() async {
    if (_backendUserId == null) return;
    final count = await ApiService.instance.fetchUnreadNotificationCount();
    if (count != _unreadNotificationCount) {
      _unreadNotificationCount = count;
      notifyListeners();
    }
  }

  void setUnreadNotificationCount(int count) {
    _unreadNotificationCount = count;
    notifyListeners();
  }

  Future<void> dismissBatteryCard() async {
    _batteryCardDismissed = true;
    notifyListeners();
    try {
      await _storage.write(key: 'battery_card_dismissed', value: 'true');
    } catch (_) {}
  }

  Future<void> saveUserSession({
    required String token,
    required String userId,
    required bool isProfileCompleted,
    String? email,
    String? name,
    String? phone,
    Map<String, dynamic>? profile,
  }) async {
    _backendUserId = userId;
    setProfileCompleted(isProfileCompleted); 
    ApiService.instance.setAuthToken(token);
    ApiService.instance.setCurrentUserId(userId);
    _hydratePersistedUserState(userId);
    _connectSocket(userId);
    _ensureSmartIncomingCallPolling();
    CallNotificationService.instance.registerTokenForUser(userId);
    loadNotificationPrefs();
    refreshUnreadNotifications();
    if (email != null && email.isNotEmpty) _userEmail = email;
    if (name != null && name.isNotEmpty) _userName = name;
    if (phone != null && phone.isNotEmpty) _userPhone = phone;
    if (profile != null) restoreUserProfileFromDb(profile);

    try {
      await _storage.write(key: 'user_token', value: token);
      await _storage.write(key: 'user_id', value: userId);
      await _storage.write(key: 'is_profile_completed', value: isProfileCompleted ? 'true' : 'false');
      if (email != null) await _storage.write(key: 'user_email', value: email);
      if (name != null) await _storage.write(key: 'user_name', value: name);
      if (phone != null) await _storage.write(key: 'user_phone', value: phone);
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[AppState] Secure storage write error: $e');
      }
    }

    syncWalletFromBackend();
    syncCreatorsFromBackend();
    fetchCallHistory();
    notifyListeners();
  }

  void restoreUserProfileFromDb(Map<String, dynamic> profileMap) {
    final name = profileMap['name'] as String?;
    final avatar = profileMap['avatarUrl'] as String?;
    final bio = profileMap['bio'] as String?;
    final city = profileMap['city'] as String?;
    final state = profileMap['state'] as String?;
    final country = profileMap['country'] as String?;
    final work = profileMap['work'] as String?;
    final lookingFor = profileMap['lookingFor'] as String?;
    final parsedAge = profileMap['age'] is int
        ? profileMap['age'] as int
        : int.tryParse(profileMap['age']?.toString() ?? '');
    final isCompleted = profileMap['isCompleted'] == true;

    final gallery = profileMap['galleryPhotos'] != null
        ? List<String>.from(profileMap['galleryPhotos'])
        : <String>[];
    final interests = profileMap['interests'] != null
        ? List<String>.from(profileMap['interests'])
        : <String>[];
    final languages = profileMap['languages'] != null
        ? List<String>.from(profileMap['languages'])
        : <String>[];

    final List<Map<String, String>> parsedPrompts = [];
    if (profileMap['prompts'] is List) {
      for (final item in (profileMap['prompts'] as List)) {
        if (item is Map) {
          final q = item['question']?.toString().trim() ?? '';
          final a = item['answer']?.toString().trim() ?? '';
          if (q.isNotEmpty && a.isNotEmpty) {
            parsedPrompts.add({'question': q, 'answer': a});
          }
        }
      }
    }

    final education = profileMap['education'] as String?;
    final heightCm = (profileMap['heightCm'] as num?)?.toInt();
    final hideCity = profileMap['hideCity'] as bool?;
    final hideOnlineStatus = profileMap['hideOnlineStatus'] as bool?;
    final completeness = (profileMap['profileCompleteness'] as num?)?.toInt();
    final completenessHint = profileMap['completenessHint'] as String?;
    final phoneVerified = profileMap['phoneVerified'] as bool?;
    final photoVerified = profileMap['photoVerified'] as bool?;
    final photoCount = (profileMap['photoCount'] as num?)?.toInt();
    final isPublished = profileMap['isPublished'] as bool?;
    final lastActiveAt = profileMap['lastActiveAt'] != null
        ? DateTime.tryParse(profileMap['lastActiveAt'].toString())
        : null;

    _userProfile = _userProfile.copyWith(
      name: (name != null && name.isNotEmpty) ? name : _userProfile.name,
      explicitAge: (parsedAge != null && parsedAge >= 18) ? parsedAge : _userProfile.explicitAge,
      photoUrl: (avatar != null && avatar.isNotEmpty) ? avatar : _userProfile.photoUrl,
      bio: (bio != null && bio.isNotEmpty) ? bio : _userProfile.bio,
      work: (work != null && work.isNotEmpty) ? work : _userProfile.work,
      job: (work != null && work.isNotEmpty) ? work : _userProfile.job,
      education: (education != null && education.isNotEmpty) ? education : _userProfile.education,
      heightCm: heightCm ?? _userProfile.heightCm,
      lookingFor: (lookingFor != null && lookingFor.isNotEmpty) ? lookingFor : _userProfile.lookingFor,
      prompts: parsedPrompts.isNotEmpty ? parsedPrompts : _userProfile.prompts,
      city: (city != null && city.isNotEmpty) ? city : _userProfile.city,
      state: (state != null && state.isNotEmpty) ? state : _userProfile.state,
      country: (country != null && country.isNotEmpty) ? country : _userProfile.country,
      galleryPhotos: gallery.isNotEmpty ? gallery : _userProfile.galleryPhotos,
      interests: interests.isNotEmpty ? interests : _userProfile.interests,
      languages: languages.isNotEmpty ? languages : _userProfile.languages,
      hideCity: hideCity ?? _userProfile.hideCity,
      hideOnlineStatus: hideOnlineStatus ?? _userProfile.hideOnlineStatus,
      profileCompleteness: completeness ?? _userProfile.profileCompleteness,
      completenessHint: completenessHint ?? _userProfile.completenessHint,
      phoneVerified: phoneVerified ?? _userProfile.phoneVerified,
      photoVerified: photoVerified ?? _userProfile.photoVerified,
      photoCount: photoCount ?? (gallery.isNotEmpty ? gallery.length : _userProfile.photoCount),
      isPublished: isPublished ?? _userProfile.isPublished,
      lastActiveAt: lastActiveAt ?? _userProfile.lastActiveAt,
      profileCompleted: isCompleted,
    );

    if (name != null && name.isNotEmpty) _userName = name;
    if (bio != null && bio.isNotEmpty) _userBio = bio;
    if (city != null && city.isNotEmpty) _userCity = city;
    notifyListeners();
  }

  Future<void> logout() async {
    await CallNotificationService.instance.unregisterCurrentToken();
    _stopIncomingCallPollTimer();
    _txSyncDebounceTimer?.cancel();
    _txSyncDebounceTimer = null;
    _unreadNotificationCount = 0;
    _socket?.disconnect();
    _socket?.dispose();
    _socket = null;
    _socketToken = null;
    _incomingCall = null;
    _handledCallIds.clear();
    _backendUserId = null;
    _isCreator = false;
    _userName = '';
    _userEmail = '';
    _userPhone = '';
    _userCity = '';
    _userBio = '';
    _availableCoins = 0;
    _lockedCoins = 0;
    _welcomeBonusClaimed = true;
    _claimingWelcomeBonus = false;
    _creatorEarnings = 0.0;
    _transactions.clear();
    _processedTransactionIds.clear();
    _callHistory.clear();
    _likedCreatorIds.clear();
    _followedCreatorIds.clear();
    _savedCreatorIds.clear();
    _creatorFansActivity.clear();
    _creatorLikeCounts.clear();
    _creatorFollowerCounts.clear();
    _userProfile = const UserProfile(
      name: '',
      photoUrl: '',
      galleryPhotos: [],
      bio: '',
      city: '',
      state: '',
      country: 'India',
      interests: [],
      languages: [],
      profileCompleted: false,
      currentStep: 1,
    );
    ApiService.instance.clearAuthToken();
    try {
      await FirebaseAuth.instance.signOut();
    } catch (_) {}
    try {
      await GoogleSignIn().signOut();
    } catch (_) {}
    try {
      await _storage.deleteAll();
    } catch (_) {}
    notifyListeners();
  }

  bool _isSyncingCreators = false;
  bool get isSyncingCreators => _isSyncingCreators;

  bool _creatorsSyncFailed = false;
  bool get creatorsSyncFailed => _creatorsSyncFailed;

  bool _isSyncingProfile = false;
  bool get isSyncingProfile => _isSyncingProfile;

  Future<void> syncUserProfileFromBackend() async {
    if (_backendUserId == null || _isSyncingProfile) return;
    _isSyncingProfile = true;
    notifyListeners();
    try {
      final meRes = await ApiService.instance
          .getMe(userId: _backendUserId!)
          .timeout(const Duration(seconds: 8));
      if (meRes['success'] == true && meRes['user'] != null) {
        final userMap = meRes['user'] as Map<String, dynamic>;
        final profile = userMap['profile'] as Map<String, dynamic>?;
        if (profile != null) {
          restoreUserProfileFromDb(profile);
        }
        if (userMap['isCreator'] == true) {
          setCreatorStatus(true);
        }
      }
    } catch (_) {}
    _isSyncingProfile = false;
    notifyListeners();
  }

  Future<void> syncCreatorsFromBackend({bool silent = false}) async {
    if (!silent) {
      _isSyncingCreators = true;
      _creatorsSyncFailed = false;
      notifyListeners();
    }
    try {
      final live = await ApiService.instance.fetchCreators();
      _creatorsSyncFailed = ApiService.instance.lastCreatorsFetchFailed;
      if (!_creatorsSyncFailed) {
        _allCreators.clear();
        _allCreators.addAll(live);
        for (final c in live) {
          if (!_inFlightLikeIds.contains(c.id)) {
            _creatorLikeCounts[c.id] = c.likesCount;
          }
          if (!_inFlightFollowIds.contains(c.id)) {
            final parsedFollowers = int.tryParse(c.followers);
            if (parsedFollowers != null) {
              _creatorFollowerCounts[c.id] = parsedFollowers;
            }
          }
        }
        _storage
            .write(
              key: 'creators_cache_v1',
              value: jsonEncode(live.map((c) => c.toJson()).toList()),
            )
            .catchError((_) {});
      }

      if (_backendUserId != null) {
        final appStatus = await ApiService.instance.getCreatorApplicationStatus(_backendUserId!);
        if (appStatus['status'] == 'APPROVED') {
          setCreatorStatus(true);
        }
        final interactions = await ApiService.instance.fetchMyInteractions();
        if (interactions['success'] == true) {
          final serverLiked = (interactions['likedCreatorIds'] as List?)
                  ?.map((e) => e.toString())
                  .where((e) => e.isNotEmpty)
                  .toSet() ??
              <String>{};
          final serverFollowed = (interactions['followedCreatorIds'] as List?)
                  ?.map((e) => e.toString())
                  .where((e) => e.isNotEmpty)
                  .toSet() ??
              <String>{};

          for (final inflight in _inFlightLikeIds) {
            if (_likedCreatorIds.contains(inflight)) {
              serverLiked.add(inflight);
            } else {
              serverLiked.remove(inflight);
            }
          }
          for (final inflight in _inFlightFollowIds) {
            if (_followedCreatorIds.contains(inflight)) {
              serverFollowed.add(inflight);
            } else {
              serverFollowed.remove(inflight);
            }
          }

          _likedCreatorIds
            ..clear()
            ..addAll(serverLiked);
          _followedCreatorIds
            ..clear()
            ..addAll(serverFollowed);
          _persistInteractions();
        }
      }
    } catch (_) {
      if (!silent) {
        _creatorsSyncFailed = true;
      }
    } finally {
      if (!silent) {
        _isSyncingCreators = false;
      }
      notifyListeners();
    }
  }

  void setCreatorStatus(bool val) {
    _isCreator = val;
    final uid = _backendUserId;
    if (uid != null && uid.isNotEmpty) {
      _storage.write(key: 'is_creator_$uid', value: val ? 'true' : 'false').catchError((_) {});
    }
    notifyListeners();
  }

  String get userPhoto => _userProfile.photoUrl;

  Future<void> syncWalletFromBackend() async {
    if (_backendUserId == null) return;
    try {
      final data = await ApiService.instance.fetchWalletStatus(_backendUserId!);
      if (data != null) {
        final bal = (data['balance'] as num?)?.toInt();
        if (bal != null) _availableCoins = bal;
        if (data.containsKey('welcomeBonusClaimed')) {
          _welcomeBonusClaimed = data['welcomeBonusClaimed'] == true;
        }
        final bonusAmt = (data['welcomeBonusAmount'] as num?)?.toInt();
        if (bonusAmt != null && bonusAmt > 0) {
          _welcomeBonusAmount = bonusAmt;
        }
        notifyListeners();
      }
    } catch (_) {}
    await syncTransactionsFromBackend();
  }

  Future<Map<String, dynamic>> claimWelcomeBonus() async {
    if (_claimingWelcomeBonus || _welcomeBonusClaimed) {
      return {'success': false, 'error': 'Bonus already claimed.'};
    }
    _claimingWelcomeBonus = true;
    notifyListeners();
    try {
      final res = await ApiService.instance.claimWelcomeBonus();
      if (res['success'] == true) {
        final bal = (res['balance'] as num?)?.toInt();
        if (bal != null) {
          _availableCoins = bal;
        } else {
          _availableCoins += _welcomeBonusAmount;
        }
        _welcomeBonusClaimed = true;
        unawaited(syncTransactionsFromBackend());
        return res;
      }
      if (res['statusCode'] == 409) {
        _welcomeBonusClaimed = true;
      }
      return res;
    } finally {
      _claimingWelcomeBonus = false;
      notifyListeners();
    }
  }

  Future<void> syncTransactionsFromBackend({String period = 'all'}) async {
    if (_backendUserId == null || _backendUserId!.isEmpty) return;
    try {
      final rows = await ApiService.instance.fetchWalletTransactions(
        userId: _backendUserId,
        period: period,
      );
      final parsed = rows.map((m) {
        final rawType = (m['type']?.toString() ?? '').toUpperCase();
        final rawCoins = (m['coins'] as num?)?.toInt() ?? 0;
        final isCredit = rawType == 'PURCHASE' ||
            rawType == 'CREATOR_EARNING' ||
            rawType == 'CREATOR_CREDIT' ||
            rawType == 'REFUND' ||
            (rawCoins > 0 &&
                rawType != 'CALL_DEDUCTION' &&
                rawType != 'CALL_DEBIT' &&
                rawType != 'WITHDRAWAL' &&
                rawType != 'WITHDRAW_HOLD' &&
                rawType != 'COMMISSION' &&
                rawType != 'CREATOR_FEE');
        TransactionType txType;
        switch (rawType) {
          case 'CALL_DEDUCTION':
          case 'CALL_DEBIT':
          case 'COMMISSION':
          case 'CREATOR_FEE':
            txType = TransactionType.callUsage;
            break;
          case 'PHOTO_PURCHASE':
            txType = TransactionType.photoPurchase;
            break;
          case 'REFUND':
            txType = TransactionType.refund;
            break;
          case 'SESSION_HOLD':
          case 'WITHDRAW_HOLD':
            txType = TransactionType.sessionHold;
            break;
          case 'CREATOR_CREDIT':
          case 'CREATOR_EARNING':
          case 'PURCHASE':
          default:
            txType = TransactionType.purchase;
        }
        final rawTs = DateTime.tryParse(m['createdAt']?.toString() ?? '');
        return WalletTransaction(
          id: m['id']?.toString() ?? '',
          description: m['description']?.toString() ?? rawType,
          coins: rawCoins.abs(),
          amountInr: (m['amountInr'] as num?)?.toDouble(),
          isCredit: isCredit,
          type: txType,
          status: m['status']?.toString() ?? 'Completed',
          timestamp: (rawTs ?? DateTime.now()).toLocal(),
        );
      }).toList();
      _transactions
        ..clear()
        ..addAll(parsed);
      notifyListeners();
    } catch (_) {}
  }

  Future<void> fetchCallHistory() async {
    if (_backendUserId == null || _backendUserId!.isEmpty) return;
    try {
      final rows = await ApiService.instance.fetchCallHistory(userId: _backendUserId);
      final parsed = rows.map(CallRecord.fromJson).toList();
      _callHistory
        ..clear()
        ..addAll(parsed);
      notifyListeners();
    } catch (_) {}
  }

  bool _isCreator = false;
  bool get isCreator => _isCreator || _allCreators.any((c) => _backendUserId != null && c.userId == _backendUserId);

  // User Profile & Onboarding State
  UserProfile _userProfile = const UserProfile(
    name: '',
    photoUrl: '',
    galleryPhotos: [],
    bio: '',
    city: '',
    state: '',
    country: 'India',
    interests: [],
    languages: [],
    profileCompleted: false,
    currentStep: 1,
  );
  UserProfile get userProfile => _userProfile;
  bool get isProfileCompleted => _userProfile.profileCompleted;

  String _userName = '';
  String get userName => _userProfile.name.isNotEmpty ? _userProfile.name : (_userName.isNotEmpty ? _userName : 'User');
  String _userPhone = '';
  String get userPhone => _userPhone;
  String _userEmail = '';
  String get userEmail => _userEmail;
  String _userCity = '';
  String get userCity => _userProfile.city.isNotEmpty
      ? '${_userProfile.city}${_userProfile.state.isNotEmpty ? ', ${_userProfile.state}' : ''}'
      : _userCity;
  String _userBio = '';
  String get userBio => _userProfile.bio.isNotEmpty ? _userProfile.bio : _userBio;

  void saveOnboardingDraft(UserProfile draft) {
    _userProfile = draft;
    notifyListeners();
  }

  Future<bool> completeProfileSetup(UserProfile finalProfile) async {
    _userProfile = finalProfile.copyWith(
      profileCompleted: true,
      currentStep: 10,
    );
    _userName = _userProfile.name;
    _userCity = '${_userProfile.city}, ${_userProfile.state}';
    _userBio = _userProfile.bio;
    notifyListeners();

    bool syncSuccess = true;
    if (_backendUserId != null) {
      final res = await syncProfileWithResult(publish: _userProfile.galleryPhotos.length == 6);
      syncSuccess = res['success'] == true;
    }

    try {
      await _storage.write(key: 'is_profile_completed', value: 'true');
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[AppState] Error saving profile completion flag: $e');
      }
    }

    return syncSuccess;
  }

  Future<bool> becomeCreator({
    required String profession,
    required int videoCallPrice,
    int voiceCallPrice = 300,
    int photoPrice = 200,
    String? bio,
    List<String>? tags,
    List<String>? languages,
    String tier = 'VIP',
  }) async {
    if (_backendUserId == null) return false;
    final success = await ApiService.instance.registerAsCreator(
      userId: _backendUserId!,
      profession: profession,
      videoCallPrice: videoCallPrice,
      voiceCallPrice: voiceCallPrice,
      photoPrice: photoPrice,
      bio: bio ?? _userProfile.bio,
      tags: tags,
      languages: languages,
      tier: tier,
    );
    if (success) {
      _isCreator = true;
      await syncCreatorsFromBackend();
      notifyListeners();
    }
    return success;
  }

  void setProfileCompleted(bool completed) {
    _userProfile = _userProfile.copyWith(profileCompleted: completed);
    notifyListeners();
  }

  void addGalleryPhoto(String url) {
    final list = List<String>.from(_userProfile.galleryPhotos);
    if (list.length < 6) {
      list.add(url);
      _userProfile = _userProfile.copyWith(galleryPhotos: list);
      notifyListeners();
    }
  }

  void removeGalleryPhoto(int index) {
    final list = List<String>.from(_userProfile.galleryPhotos);
    if (index >= 0 && index < list.length && list.length > 1) {
      list.removeAt(index);
      _userProfile = _userProfile.copyWith(
        galleryPhotos: list,
        photoUrl: index == 0 && list.isNotEmpty ? list.first : _userProfile.photoUrl,
      );
      notifyListeners();
    }
  }

  void setMainGalleryPhoto(int index) {
    final list = List<String>.from(_userProfile.galleryPhotos);
    if (index > 0 && index < list.length) {
      final selected = list.removeAt(index);
      list.insert(0, selected);
      _userProfile = _userProfile.copyWith(
        galleryPhotos: list,
        photoUrl: selected,
      );
      notifyListeners();
    }
  }

  void reorderGalleryPhotos(int oldIndex, int newIndex) {
    final list = List<String>.from(_userProfile.galleryPhotos);
    if (oldIndex < newIndex) {
      newIndex -= 1;
    }
    final item = list.removeAt(oldIndex);
    list.insert(newIndex, item);
    _userProfile = _userProfile.copyWith(
      galleryPhotos: list,
      photoUrl: list.isNotEmpty ? list.first : _userProfile.photoUrl,
    );
    notifyListeners();
  }

  void updatePrivacySettings({
    bool? hideOnlineStatus,
    bool? hideDistance,
    String? appLanguage,
  }) {
    _userProfile = _userProfile.copyWith(
      hideOnlineStatus: hideOnlineStatus,
      hideDistance: hideDistance,
      appLanguage: appLanguage,
    );
    notifyListeners();
  }

  void blockUser(String name) {
    final list = List<String>.from(_userProfile.blockedUsers);
    if (!list.contains(name)) {
      list.add(name);
      _userProfile = _userProfile.copyWith(blockedUsers: list);
      notifyListeners();
    }
  }

  void unblockUser(String name) {
    final list = List<String>.from(_userProfile.blockedUsers);
    list.remove(name);
    _userProfile = _userProfile.copyWith(blockedUsers: list);
    notifyListeners();
  }

  Future<bool> deleteUserAccount() async {
    final userId = _backendUserId;
    if (userId != null && userId.isNotEmpty) {
      try {
        await ApiService.instance.deleteAccount(userId);
      } catch (e) {
        if (kDebugMode) {
          debugPrint('[AppState] Error during remote deleteAccount: $e');
        }
      }
    }
    await logout();
    return true;
  }

  void updateUserProfile({
    String? name,
    String? phone,
    String? city,
    String? state,
    String? bio,
    DateTime? dob,
    String? gender,
    String? photoUrl,
    List<String>? interests,
    List<String>? languages,
  }) {
    if (name != null) _userName = name;
    if (phone != null) _userPhone = phone;
    if (city != null) _userCity = city;
    if (bio != null) _userBio = bio;
    _userProfile = _userProfile.copyWith(
      name: name,
      city: city,
      state: state,
      bio: bio,
      dob: dob,
      gender: gender,
      photoUrl: photoUrl,
      interests: interests,
      languages: languages,
    );
    notifyListeners();
  }

  void updateFullProfile({
    String? name,
    DateTime? dob,
    int? explicitAge,
    String? gender,
    String? bio,
    String? city,
    String? state,
    String? height,
    int? heightCm,
    String? job,
    String? work,
    String? education,
    String? instagram,
    String? lookingFor,
    List<String>? galleryPhotos,
    List<String>? interests,
    List<String>? languages,
    List<Map<String, String>>? prompts,
    bool? hideCity,
    bool? hideOnlineStatus,
  }) {
    if (name != null && name.isNotEmpty) _userName = name;
    if (city != null && city.isNotEmpty) _userCity = city;
    if (bio != null) _userBio = bio;
    _userProfile = _userProfile.copyWith(
      name: name,
      dob: dob,
      explicitAge: explicitAge,
      gender: gender,
      bio: bio,
      city: city,
      state: state,
      height: height,
      heightCm: heightCm,
      job: work ?? job,
      work: work ?? job,
      education: education,
      instagram: instagram,
      lookingFor: lookingFor,
      galleryPhotos: galleryPhotos,
      photoUrl: (galleryPhotos != null && galleryPhotos.isNotEmpty) ? galleryPhotos.first : _userProfile.photoUrl,
      interests: interests,
      languages: languages,
      prompts: prompts,
      hideCity: hideCity,
      hideOnlineStatus: hideOnlineStatus,
    );
    unawaited(_persistUserProfile());
    notifyListeners();
  }

  Future<Map<String, dynamic>> syncProfileWithResult({bool publish = false}) async {
    final uid = _backendUserId;
    if (uid == null || uid.isEmpty) {
      return {'success': false, 'error': 'Please login first'};
    }

    final payload = <String, dynamic>{
      'userId': uid,
      'name': _userProfile.name,
      if (_userProfile.age >= 18 && _userProfile.age <= 99) 'age': _userProfile.age,
      'bio': _userProfile.bio,
      'work': _userProfile.work.isNotEmpty ? _userProfile.work : _userProfile.job,
      'education': _userProfile.education,
      'heightCm': _userProfile.heightCm,
      'lookingFor': _userProfile.lookingFor,
      'prompts': _userProfile.prompts,
      'city': _userProfile.city,
      'state': _userProfile.state,
      'country': _userProfile.country,
      'avatarUrl': _userProfile.photoUrl,
      'galleryPhotos': _userProfile.galleryPhotos,
      'interests': _userProfile.interests,
      'languages': _userProfile.languages,
      'hideCity': _userProfile.hideCity,
      'hideOnlineStatus': _userProfile.hideOnlineStatus,
      'isCompleted': true,
      'currentStep': 10,
      if (publish) 'publish': true,
    };

    unawaited(_persistUserProfile());
    final res = await ApiService.instance.updateProfile(payload);
    if (res['success'] == true) {
      final p = res['profile'];
      if (p is Map<String, dynamic>) {
        restoreUserProfileFromDb({
          ...p,
          'profileCompleteness': res['profileCompleteness'] ?? p['profileCompleteness'],
          'completenessHint': res['completenessHint'] ?? p['completenessHint'],
          'photoCount': res['photoCount'] ?? p['photoCount'],
          'isPublished': res['isPublished'] ?? p['isPublished'],
        });
        unawaited(_persistUserProfile());
      }
      notifyListeners();
    }
    return res;
  }

  Future<bool> syncProfileToBackend() async {
    final res = await syncProfileWithResult();
    return res['success'] == true;
  }

  // LinkUp Coins Unified Wallet State (V1 Single Virtual Currency)
  int _availableCoins = 0; // Available Coins ready to spend
  int get availableCoins => _availableCoins;

  bool _welcomeBonusClaimed = true;
  int _welcomeBonusAmount = 50;
  bool _claimingWelcomeBonus = false;
  bool get showWelcomeBonusBanner => !_welcomeBonusClaimed;
  int get welcomeBonusAmount => _welcomeBonusAmount;
  bool get isClaimingWelcomeBonus => _claimingWelcomeBonus;

  @visibleForTesting
  void setWelcomeBonusEligibleForTest(bool eligible) {
    _welcomeBonusClaimed = !eligible;
    notifyListeners();
  }

  int _lockedCoins = 0; // Locked Coins for ongoing sessions
  int get lockedCoins => _lockedCoins;
  int get reservedCoins => _lockedCoins;

  int get totalCoins => _availableCoins + _lockedCoins; // 1,100 Total Coins

  // Backward-compatibility getters
  int get diamondBalance => _availableCoins;
  double get walletBalance => _availableCoins.toDouble();
  double get reservedBalance => _lockedCoins.toDouble();
  double _creatorEarnings = 0.0;
  double get creatorEarnings => _creatorEarnings;

  final Set<String> _processedTransactionIds = {};

  final List<WalletTransaction> _transactions = [];
  List<WalletTransaction> get transactions => List.unmodifiable(_transactions);

  // Admin Settings
  AdminSettingsModel _adminSettings = const AdminSettingsModel();
  AdminSettingsModel get adminSettings => _adminSettings;

  void updateAdminSettings(AdminSettingsModel settings) {
    _adminSettings = settings;
    _appConfig = {
      ..._appConfig,
      'isVideoConnectionEnabled': settings.isVideoConnectionEnabled,
      'isFreezeBalance': settings.isFreezeBalance,
      'paymentUpiId': settings.paymentUpiId,
    };
    notifyListeners();
  }

  // Video Call History State
  final List<CallRecord> _callHistory = [];

  List<CallRecord> get callHistory => List.unmodifiable(_callHistory);

  void addCallRecord(CallRecord record) {
    _callHistory.insert(0, record);
    notifyListeners();
  }

  void clearCallHistory() {
    _callHistory.clear();
    notifyListeners();
  }

  void deleteCallRecord(String id) {
    _callHistory.removeWhere((c) => c.id == id);
    notifyListeners();
  }

  // Creators Listing
  final List<CreatorModel> _allCreators = [];
  List<CreatorModel> get discoveryCreators => _allCreators
      .where((c) => _backendUserId == null || _backendUserId!.isEmpty || c.userId != _backendUserId)
      .toList();
  List<CreatorModel> get activeCreators =>
      discoveryCreators.where((c) => c.isActive).toList();
  List<CreatorModel> get allCreators => _allCreators;

  // Global Liked, Followed & Saved Creators State (Instagram-Style Favorites & Bookmarks)
  final Set<String> _likedCreatorIds = {};
  final Set<String> _savedCreatorIds = {};
  final Set<String> _followedCreatorIds = {};
  final Set<String> _inFlightLikeIds = {};
  final Set<String> _inFlightFollowIds = {};
  final Map<String, int> _creatorLikeCounts = {};
  final Map<String, int> _creatorFollowerCounts = {};

  Set<String> get likedCreatorIds => _likedCreatorIds;
  Set<String> get savedCreatorIds => _savedCreatorIds;
  Set<String> get followedCreatorIds => _followedCreatorIds;

  int get likedCount => _likedCreatorIds.length;
  int get savedCount => _savedCreatorIds.length;
  int get followedCount => _followedCreatorIds.length;

  bool isCreatorLiked(String id) => _likedCreatorIds.contains(id);
  bool isCreatorSaved(String id) => _savedCreatorIds.contains(id);
  bool isCreatorFollowed(String id) => _followedCreatorIds.contains(id);

  int getCreatorLikeCount(String id, {int initialCount = 0}) {
    return _creatorLikeCounts[id] ?? initialCount;
  }

  void setCreatorLikeCount(String id, int count) {
    _creatorLikeCounts[id] = count;
    notifyListeners();
  }

  final List<Map<String, dynamic>> _creatorFansActivity = [];
  List<Map<String, dynamic>> get creatorFansActivity => _creatorFansActivity;

  void addFanActivity({
    required String creatorId,
    required String action,
    String? fanName,
    String? fanPhoto,
    String? fanCity,
    String? fanBio,
  }) {
    final name = fanName ?? (userName.isNotEmpty ? userName : 'LinkUp Member');
    final photo = fanPhoto ?? userPhoto;
    final city = fanCity ?? (userCity.isNotEmpty ? userCity : 'Chennai');
    final bio = fanBio ?? (userBio.isNotEmpty ? userBio : 'Active on LinkUp looking for 1-on-1 video calls!');
    final type = action == 'follow' ? 'Started Following you' : 'Liked your profile';
    final uid = backendUserId ?? 'user_me';

    _creatorFansActivity.removeWhere((item) =>
        item['userId'] == uid &&
        item['action'] == action &&
        item['creatorId'] == creatorId);

    _creatorFansActivity.insert(0, {
      'id': 'fan_${DateTime.now().millisecondsSinceEpoch}',
      'userId': uid,
      'creatorId': creatorId,
      'name': name,
      'age': _userProfile.age > 0 ? _userProfile.age : 22,
      'avatar': photo,
      'city': city,
      'bio': bio,
      'work': _userProfile.work.isNotEmpty ? _userProfile.work : _userProfile.job,
      'lookingFor': _userProfile.lookingFor,
      'prompts': List<Map<String, String>>.from(_userProfile.prompts),
      'type': type,
      'action': action,
      'galleryPhotos': List<String>.from(_userProfile.galleryPhotos),
      'interests': List<String>.from(_userProfile.interests),
      'languages': List<String>.from(_userProfile.languages),
      'time': 'Just now',
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    });
    notifyListeners();
  }

  Future<void> toggleLikeCreator(String id) async {
    final bool wasLiked = _likedCreatorIds.contains(id);
    final int fallbackCount = getCreatorById(id)?.likesCount ?? (wasLiked ? 1 : 0);
    final int previousCount = _creatorLikeCounts[id] ?? fallbackCount;
    final bool nowLiked = !wasLiked;

    _inFlightLikeIds.add(id);
    if (nowLiked) {
      _likedCreatorIds.add(id);
      _creatorLikeCounts[id] = previousCount + 1;
      addFanActivity(creatorId: id, action: 'like');
    } else {
      _likedCreatorIds.remove(id);
      _creatorLikeCounts[id] = previousCount > 0 ? previousCount - 1 : 0;
      _creatorFansActivity.removeWhere((item) =>
          item['userId'] == (backendUserId ?? 'user_me') &&
          item['action'] == 'like' &&
          item['creatorId'] == id);
    }
    _persistInteractions();
    notifyListeners();

    final uid = _backendUserId;
    if (uid != null && uid.isNotEmpty) {
      try {
        final res = await ApiService.instance.interactWithCreator(
          creatorId: id,
          userId: uid,
          action: 'like',
          active: nowLiked,
        );
        if (res['success'] != true) {
          // Roll back optimistic update on failure
          if (wasLiked) {
            _likedCreatorIds.add(id);
          } else {
            _likedCreatorIds.remove(id);
          }
          _creatorLikeCounts[id] = previousCount;
          _persistInteractions();
          notifyListeners();
        } else {
          if (res['likesCount'] is int) {
            _creatorLikeCounts[id] = res['likesCount'] as int;
            notifyListeners();
          }
        }
      } finally {
        _inFlightLikeIds.remove(id);
      }
    } else {
      _inFlightLikeIds.remove(id);
    }
  }

  int getCreatorFollowerCount(String id, {int initialCount = 0}) {
    return _creatorFollowerCounts[id] ?? initialCount;
  }

  void setCreatorFollowerCount(String id, int count) {
    _creatorFollowerCounts[id] = count;
    notifyListeners();
  }

  Future<void> toggleFollowCreator(String id) async {
    final bool wasFollowed = _followedCreatorIds.contains(id);
    final int fallbackFollowers = int.tryParse(getCreatorById(id)?.followers ?? '0') ?? (wasFollowed ? 1 : 0);
    final int previousCount = _creatorFollowerCounts[id] ?? fallbackFollowers;
    final bool nowFollowed = !wasFollowed;

    _inFlightFollowIds.add(id);
    if (nowFollowed) {
      _followedCreatorIds.add(id);
      _creatorFollowerCounts[id] = previousCount + 1;
      addFanActivity(creatorId: id, action: 'follow');
    } else {
      _followedCreatorIds.remove(id);
      _creatorFollowerCounts[id] = previousCount > 0 ? previousCount - 1 : 0;
      _creatorFansActivity.removeWhere((item) =>
          item['userId'] == (backendUserId ?? 'user_me') &&
          item['action'] == 'follow' &&
          item['creatorId'] == id);
    }
    _persistInteractions();
    notifyListeners();

    final uid = _backendUserId;
    if (uid != null && uid.isNotEmpty) {
      try {
        final res = await ApiService.instance.interactWithCreator(
          creatorId: id,
          userId: uid,
          action: 'follow',
          active: nowFollowed,
        );
        if (res['success'] != true) {
          // Roll back optimistic update on failure
          if (wasFollowed) {
            _followedCreatorIds.add(id);
          } else {
            _followedCreatorIds.remove(id);
          }
          _creatorFollowerCounts[id] = previousCount;
          _persistInteractions();
          notifyListeners();
        } else if (res['followers'] != null) {
          final serverFollowers = int.tryParse(res['followers'].toString());
          if (serverFollowers != null) {
            _creatorFollowerCounts[id] = serverFollowers;
            notifyListeners();
          }
        }
      } finally {
        _inFlightFollowIds.remove(id);
      }
    } else {
      _inFlightFollowIds.remove(id);
    }
  }

  void toggleSaveCreator(String id) {
    if (_savedCreatorIds.contains(id)) {
      _savedCreatorIds.remove(id);
    } else {
      _savedCreatorIds.add(id);
    }
    _persistInteractions();
    notifyListeners();
  }

  List<CreatorModel> get likedCreators =>
      _allCreators.where((c) => _likedCreatorIds.contains(c.id)).toList();

  List<CreatorModel> get savedCreators =>
      _allCreators.where((c) => _savedCreatorIds.contains(c.id)).toList();

  List<CreatorModel> get followedCreators =>
      _allCreators.where((c) => _followedCreatorIds.contains(c.id)).toList();

  CreatorModel? getCreatorById(String id) {
    try {
      return _allCreators.firstWhere((c) => c.id == id);
    } catch (_) {
      return null;
    }
  }

  // ---------------------------------------------------------------------------
  // LinkUp Coins Purchase Flow (Razorpay UPI / Card / Netbanking with Signature Check)
  // ---------------------------------------------------------------------------
  bool purchaseCoins({
    required CoinPackage package,
    required String transactionId,
    String paymentMethod = 'UPI',
  }) {
    // Prevent duplicate wallet credits for the same transaction (PRD Requirement)
    if (_processedTransactionIds.contains(transactionId)) {
      return false;
    }

    _processedTransactionIds.add(transactionId);
    _availableCoins += package.coins;

    _transactions.insert(
      0,
      WalletTransaction(
        id: transactionId,
        description: 'LinkUp Coins Purchase (${package.coins} Coins)',
        coins: package.coins,
        amountInr: package.priceInr.toDouble(),
        isCredit: true,
        type: TransactionType.purchase,
        status: 'Completed',
        timestamp: DateTime.now(),
      ),
    );

    notifyListeners();

    if (_backendUserId != null) {
      ApiService.instance.rechargeWallet(
        userId: _backendUserId!,
        coins: package.coins,
        amountInr: package.priceInr.toDouble(),
      );
    }
    return true;
  }

  // Diamond Recharge Flow (Backward-compatible adapter)
  bool rechargeDiamonds({
    required DiamondPackage package,
    required String transactionId,
  }) {
    return purchaseCoins(package: package, transactionId: transactionId);
  }

  // Call Pre-Check (Section 5 & 10)
  CallCheckResult canStartVideoCall(CreatorModel creator, {int? minMinutes}) {
    // 1. Admin Video Control check (PRD Section 6B)
    if (!isVideoConnectionEnabled) {
      return const CallCheckResult(
        isAllowed: false,
        errorMessage: 'Video connections are temporarily disabled by the administrator.',
      );
    }

    // 2. Admin Wallet Freeze check (PRD Section 6A)
    if (isFreezeBalance) {
      return const CallCheckResult(
        isAllowed: false,
        errorMessage: 'Your coin balance is currently frozen per administrative restrictions.',
      );
    }

    // 3. Insufficient balance check (PRD Section 5 & 14)
    final requiredMinutes = minMinutes ?? minBalanceMinutes;
    final ratePerMin = (creator.isHappyHour && creator.effectiveRatePerMin > 0)
        ? creator.effectiveRatePerMin
        : creator.diamondsPerMin;
    final requiredCoins = ratePerMin * requiredMinutes;
    if (_availableCoins < requiredCoins) {
      return CallCheckResult(
        isAllowed: false,
        errorMessage: 'Minimum $requiredCoins Coins ($requiredMinutes mins) required to start this connection.',
        isInsufficientBalance: true,
      );
    }

    return const CallCheckResult(isAllowed: true);
  }

  // Deduct coins for ongoing call
  bool deductDiamonds(int amount, String creatorName) {
    if (isFreezeBalance) return false;
    if (_availableCoins < amount) return false;

    _availableCoins -= amount;
    _transactions.insert(
      0,
      WalletTransaction(
        id: 'CALL-${DateTime.now().millisecondsSinceEpoch}',
        description: 'Video Call with $creatorName',
        coins: amount,
        amountInr: amount.toDouble(),
        isCredit: false,
        type: TransactionType.callUsage,
        status: 'Completed',
        timestamp: DateTime.now(),
      ),
    );

    notifyListeners();
    return true;
  }

  // ---------------------------------------------------------------------------
  // G. Booking Workflow — Escrow Engine Methods (PDF order)
  // ---------------------------------------------------------------------------

  /// Step 4: Coins reserved -> Deducts from available coins, moves to locked bucket
  bool reserveBooking({
    required String serviceName,
    required double amount,
    required String creatorName,
  }) {
    final coinAmount = amount.round();
    if (_availableCoins < coinAmount) return false;

    _availableCoins -= coinAmount;
    _lockedCoins += coinAmount;

    _transactions.insert(
      0,
      WalletTransaction(
        id: 'HOLD-${DateTime.now().millisecondsSinceEpoch}',
        description: 'Session Hold – $serviceName ($creatorName)',
        coins: coinAmount,
        amountInr: amount,
        isCredit: false,
        type: TransactionType.sessionHold,
        status: 'Reserved',
        timestamp: DateTime.now(),
      ),
    );

    notifyListeners();
    return true;
  }

  /// Step 5 Refund: Creator declines or 30s timeout -> 100% refund to available coins
  void refundReservedBooking({
    required String serviceName,
    required double amount,
    String reason = 'Timeout / Declined',
  }) {
    final coinAmount = amount.round();
    _lockedCoins = (_lockedCoins - coinAmount).clamp(0, 99999999);
    _availableCoins += coinAmount;

    _transactions.insert(
      0,
      WalletTransaction(
        id: 'REFUND-${DateTime.now().millisecondsSinceEpoch}',
        description: '100% Refund – $serviceName ($reason)',
        coins: coinAmount,
        amountInr: amount,
        isCredit: true,
        type: TransactionType.refund,
        status: 'Refunded',
        timestamp: DateTime.now(),
      ),
    );

    notifyListeners();
  }
}
